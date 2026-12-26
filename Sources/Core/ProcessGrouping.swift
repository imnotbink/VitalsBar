import Foundation

struct ProcessIdentity: Equatable, Sendable {
    var pid: Int32
    var parent: Int32
    /// Microseconds since 1970. Together with the pid this survives pid reuse.
    var startedAt: Int64
    var path: String
    /// macOS puts an app, everything it launches and the services working for it
    /// in one "coalition". 0 when unknown.
    var coalition: UInt64

    /// The program's name. Some tools install as "claude/versions/2.1.346",
    /// where the file name says nothing.
    var executable: String {
        let parts = path.split(separator: "/").map(String.init)
        func isVersion(_ name: String) -> Bool { name.contains(".") && name.allSatisfy { $0.isNumber || $0 == "." } }
        guard let last = parts.last else { return path }
        guard isVersion(last) else { return last }
        return parts.last { !isVersion($0) && !["versions", "bin"].contains($0) } ?? last
    }
}

struct BundleFacts: Equatable, Sendable {
    var name: String
    var identifier: String?
    var isBackgroundOnly: Bool
}

/// Who a process is shown as.
enum Owner: Hashable, Sendable {
    enum Kind: Hashable, Sendable { case system, tool, background }

    case app(path: String)
    /// A command running in a terminal window: the job matters, not "Terminal".
    case tool(name: String, terminalPath: String)
    case process(name: String, kind: Kind)
}

/// Decides which app a person would say a process belongs to.
enum ProcessGrouping {
    static let kernel = Owner.process(name: "kernel_task", kind: .system)

    private static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper", "org.tabby",
    ]
    private static let shells: Set<String> = [
        "login", "zsh", "bash", "sh", "fish", "csh", "tcsh", "ksh", "dash", "nu", "tmux", "screen",
    ]
    /// Start other people's programs; not what is using the Mac themselves.
    private static let launchers = shells.union(["cron", "sshd", "sshd-session"])
    private static let spotlight: Set<String> = [
        "mds", "mds_stores", "mdworker", "mdworker_shared", "corespotlightd", "managedcorespotlightd",
        "mdbulkimport", "mdwrite", "mdsync", "coreimportd",
    ]

    static func isShell(_ process: ProcessIdentity) -> Bool { shells.contains(process.executable) }

    static func isTerminal(_ app: String, facts: (String) -> BundleFacts) -> Bool {
        facts(app).identifier.map(terminals.contains) ?? false
    }

    /// The process that stands for each coalition: the one launchd started,
    /// oldest first.
    static func leaders(of processes: some Sequence<ProcessIdentity>) -> [UInt64: ProcessIdentity] {
        func rank(_ process: ProcessIdentity) -> (Int, Int64, Int32) {
            (process.parent <= 1 ? 0 : 1, process.startedAt, process.pid)
        }
        var leaders: [UInt64: ProcessIdentity] = [:]
        for process in processes where process.coalition != 0 {
            if let current = leaders[process.coalition], rank(current) <= rank(process) { continue }
            leaders[process.coalition] = process
        }
        return leaders
    }

    static func owners(
        of processes: [Int32: ProcessIdentity], facts: (String) -> BundleFacts
    ) -> [Int32: Owner] {
        let leaders = leaders(of: processes.values)
        return processes.mapValues { owner(of: $0, leader: leaders[$0.coalition], facts: facts) }
    }

    static func owner(
        of process: ProcessIdentity, leader: ProcessIdentity?, facts: (String) -> BundleFacts
    ) -> Owner {
        if process.pid == 0 { return kernel }
        if process.pid == 1 { return .process(name: "launchd", kind: .system) }

        let leader = leader ?? process
        let own = outermostApp(in: process.path)
        let host = outermostApp(in: leader.path)

        // A real app started by another one (a game from Steam, Blender from a
        // script) is itself. An app's background-only helper is not.
        if let own, own != host, !facts(own).isBackgroundOnly { return .app(path: own) }

        if let host {
            let isService = process.path.contains(".xpc/") // works for the terminal app itself
            if own != host, !isService, !isShell(process), isTerminal(host, facts: facts) {
                return .tool(name: own.map { facts($0).name } ?? process.executable, terminalPath: host)
            }
            return .app(path: host)
        }

        let name = leader.executable
        if spotlight.contains(name) || name.hasPrefix("spotlightknowledged") {
            return .process(name: "Spotlight", kind: .system)
        }
        // A script run by launchd, cron or over ssh: name the program it runs.
        if launchers.contains(name), kind(of: process.path) != .system {
            return .process(name: process.executable, kind: kind(of: process.path))
        }
        return .process(name: name, kind: isShell(leader) ? .tool : kind(of: leader.path))
    }

    /// "/Applications/Chrome.app/…/Helper.app/…" → "/Applications/Chrome.app".
    ///
    /// Bundles inside a framework (Python.app) and Xcode's command line tools
    /// don't count: every Python script would otherwise be called "Xcode".
    static func outermostApp(in path: String) -> String? {
        let parts = path.split(separator: "/")
        for (index, part) in parts.enumerated() {
            if part.hasSuffix(".framework") { return nil }
            guard part.hasSuffix(".app") else { continue }
            if parts.count > index + 2, parts[index + 1] == "Contents", parts[index + 2] == "Developer" { continue }
            return "/" + parts[...index].joined(separator: "/")
        }
        return nil
    }

    static func kind(of path: String) -> Owner.Kind {
        func isUnder(_ roots: [String]) -> Bool { roots.contains { path.hasPrefix($0) } }
        let tools = [
            "/usr/local/", "/opt/", "/Users/", "/Library/Developer/CommandLineTools/", "/Library/Frameworks/Python.framework/",
        ]
        if isUnder(tools) { return .tool }
        if isUnder(["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/"]) { return .system }
        return path.contains("/Contents/Developer/") ? .tool : .background
    }
}

/// Everything read about running processes at one moment.
struct ProcessSnapshot: Sendable {
    /// mach_absolute_time, which stops during sleep.
    var ticks: UInt64
    /// Wall clock in microseconds, comparable with ProcessIdentity.startedAt.
    var wallMicroseconds: Int64
    var processes: [Int32: ProcessIdentity]
    /// CPU time in mach ticks, for the processes this user may inspect.
    var cpuTicks: [Int32: UInt64]
    /// CPU time in mach ticks of commands each process started that have ended.
    var childTicks: [Int32: UInt64] = [:]
    var footprint: [Int32: UInt64]
    /// CPU time in mach ticks per coalition, including members that have exited.
    /// Empty when this macOS doesn't offer it.
    var coalitionTicks: [UInt64: UInt64]
    /// How long each coalition has had members, in mach ticks, over all its runs.
    var coalitionAge: [UInt64: UInt64] = [:]
}

/// Adds up usage per owner and turns the result into list rows.
struct UsageLedger {
    struct Entry {
        var amount = 0.0
        var parts: [String: Double] = [:]
    }

    private(set) var entries: [Owner: Entry] = [:]
    /// How many running processes each owner has, busy or not.
    private let processCounts: [Owner: Int]

    init(owners: [Int32: Owner] = [:]) {
        processCounts = owners.values.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    var total: Double { entries.values.reduce(0) { $0 + $1.amount } }

    mutating func add(_ amount: Double, to owner: Owner, part: String? = nil) {
        var entry = entries[owner] ?? Entry()
        entry.amount += amount
        if let part { entry.parts[part, default: 0] += amount }
        entries[owner] = entry
    }

    func rows(limit: Int, minimum: Double, facts: (String) -> BundleFacts) -> [UsageRow] {
        let top = entries
            .filter { $0.value.amount >= minimum }
            .sorted { ($0.value.amount, Self.id($1.key)) > ($1.value.amount, Self.id($0.key)) }
            .prefix(limit)
        let peak = top.first?.value.amount ?? 0

        return top.map { owner, entry in
            UsageRow(
                id: Self.id(owner),
                title: Self.title(owner, facts: facts),
                note: note(owner, entry: entry, facts: facts),
                iconPath: Self.iconPath(owner),
                amount: entry.amount,
                fraction: peak > 0 ? entry.amount / peak : 0
            )
        }
    }

    static func id(_ owner: Owner) -> String {
        switch owner {
        case .app(let path): return "app:\(path)"
        case .tool(let name, let terminal): return "tool:\(terminal):\(name)"
        case .process(let name, let kind): return "process:\(kind):\(name)"
        }
    }

    static func title(_ owner: Owner, facts: (String) -> BundleFacts) -> String {
        switch owner {
        case .app(let path): return facts(path).name
        case .tool(let name, _), .process(let name, _): return name
        }
    }

    private static func iconPath(_ owner: Owner) -> String? {
        switch owner {
        case .app(let path): return path
        case .tool(_, let terminal): return terminal
        case .process: return nil
        }
    }

    private func note(_ owner: Owner, entry: Entry, facts: (String) -> BundleFacts) -> String? {
        switch owner {
        case .app(let path):
            let executable = entry.parts.max { $0.value < $1.value }
            // Say what is really busy when most of an app's load is a command
            // it started, such as node inside an editor.
            if let executable, executable.value > entry.amount / 2, executable.key.hasPrefix("cmd:") {
                return "Mostly \(executable.key.dropFirst(4))"
            }
            let bundle = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            if path.hasPrefix("/System/Library/"), let known = ProcessNotes.note(for: bundle) { return known }
            let count = processCounts[owner] ?? 0
            return count > 1 ? "\(count) processes" : nil
        case .tool(_, let terminal):
            return "Running in \(facts(terminal).name)"
        case .process(let name, let kind):
            if let known = ProcessNotes.note(for: name) { return known }
            switch kind {
            case .system: return "Part of macOS"
            case .tool: return "Command line tool"
            case .background: return "Background process"
            }
        }
    }
}

enum UsageAttribution {
    /// Share of the whole machine's CPU per owner between two snapshots.
    ///
    /// Processes of this user are measured one by one. Whatever else their
    /// coalition used, meaning root helpers and commands that already finished,
    /// goes to the coalition's leader, so short-lived work isn't lost. In a
    /// terminal it goes to the job that ran those commands, such as `make`.
    static func cpu(
        from previous: ProcessSnapshot, to current: ProcessSnapshot, owners: [Int32: Owner],
        cores: Int, headline: Double?, facts: (String) -> BundleFacts
    ) -> UsageLedger {
        var ledger = UsageLedger(owners: owners)
        guard current.ticks > previous.ticks, cores > 0 else { return ledger }
        let whole = Double(current.ticks - previous.ticks) * Double(cores) / 100

        let leaders = ProcessGrouping.leaders(of: current.processes.values)
        var measured: [UInt64: Double] = [:]

        for (pid, now) in current.cpuTicks {
            guard let process = current.processes[pid], let owner = owners[pid] else { continue }
            let before: UInt64
            if let earlier = previous.processes[pid], earlier.startedAt == process.startedAt {
                guard let ticks = previous.cpuTicks[pid] else { continue }
                before = ticks
            } else {
                // New since the last snapshot: all of its time is recent. If it
                // is older than that we simply missed it, and can't say.
                guard process.startedAt >= previous.wallMicroseconds else { continue }
                before = 0
            }
            guard now > before else { continue }

            let used = Double(now - before)
            measured[process.coalition, default: 0] += used
            ledger.add(used / whole, to: owner, part: part(process, owner: owner))
        }

        for (coalition, now) in current.coalitionTicks {
            let before: UInt64
            if let earlier = previous.coalitionTicks[coalition] {
                before = earlier
            } else if let age = current.coalitionAge[coalition], age <= current.ticks - previous.ticks {
                before = 0 // new since the last snapshot
            } else {
                // A system service that starts again still carries the time of
                // all its earlier runs, so it can't be measured until next time.
                continue
            }
            guard now > before else { continue }
            let rest = Double(now - before) - (measured[coalition] ?? 0)
            guard rest > 0 else { continue }
            let owner: Owner
            if coalition == 1 {
                owner = ProcessGrouping.kernel
            } else if let leader = leaders[coalition], let known = owners[leader.pid] {
                if case .app(let app) = known, ProcessGrouping.isTerminal(app, facts: facts) {
                    let jobs = finishedCommands(in: coalition, from: previous, to: current)
                    let claimed = jobs.reduce(0) { $0 + $1.ticks }
                    // Child time can repeat what was measured above; never exceed the rest.
                    let scale = claimed > rest ? rest / claimed : 1
                    for job in jobs {
                        guard let owner = owners[job.pid] else { continue }
                        ledger.add(job.ticks * scale / whole, to: owner)
                    }
                    if rest > claimed {
                        ledger.add((rest - claimed) / whole, to: .tool(name: "Other commands", terminalPath: app))
                    }
                    continue
                }
                owner = known
            } else {
                continue
            }
            ledger.add(rest / whole, to: owner)
        }

        // Without coalition counters, be open about what can't be broken down.
        if current.coalitionTicks.isEmpty, let headline, headline - ledger.total > 1 {
            ledger.add(headline - ledger.total, to: .process(name: "Other processes", kind: .system))
        }
        return ledger
    }

    /// Time used by commands that ended since the last snapshot, by the job that
    /// ran them. Shells are left out: they would claim every job in the window.
    private static func finishedCommands(
        in coalition: UInt64, from previous: ProcessSnapshot, to current: ProcessSnapshot
    ) -> [(pid: Int32, ticks: Double)] {
        func isRunning(_ process: ProcessIdentity) -> Bool {
            current.processes[process.pid]?.startedAt == process.startedAt
        }
        // A command that ran for a while hands all its time to its parent when
        // it ends, but earlier readings already showed that under its own name.
        var alreadyShown: [Int32: UInt64] = [:]
        for ended in previous.processes.values where ended.coalition == coalition && !isRunning(ended) {
            var heir = previous.processes[ended.parent]
            for _ in 0..<32 {
                guard let candidate = heir, !isRunning(candidate) else { break }
                heir = previous.processes[candidate.parent]
            }
            guard let heir, isRunning(heir) else { continue }
            alreadyShown[heir.pid, default: 0] += (previous.cpuTicks[ended.pid] ?? 0) + (previous.childTicks[ended.pid] ?? 0)
        }

        return current.childTicks.compactMap { pid, now in
            guard let process = current.processes[pid], process.coalition == coalition,
                  !ProcessGrouping.isShell(process), ProcessGrouping.outermostApp(in: process.path) == nil else { return nil }
            var before: UInt64 = 0
            if let earlier = previous.processes[pid], earlier.startedAt == process.startedAt {
                guard let ticks = previous.childTicks[pid] else { return nil }
                before = ticks + (alreadyShown[pid] ?? 0)
            } else if process.startedAt < previous.wallMicroseconds {
                return nil
            }
            return now > before ? (pid, Double(now - before)) : nil
        }
    }

    /// Bytes per owner. `systemMemory` fills in processes of other users.
    static func memory(
        in snapshot: ProcessSnapshot, owners: [Int32: Owner], systemMemory: [Int32: UInt64]
    ) -> UsageLedger {
        var ledger = UsageLedger(owners: owners)
        for (pid, process) in snapshot.processes {
            guard let owner = owners[pid],
                  let bytes = snapshot.footprint[pid] ?? systemMemory[pid], bytes > 0 else { continue }
            ledger.add(Double(bytes), to: owner, part: part(process, owner: owner))
        }
        return ledger
    }

    static func gpu(
        percentByProcess: [Int32: Double], names: [Int32: String], unattributed: Double,
        processes: [Int32: ProcessIdentity], owners: [Int32: Owner]
    ) -> UsageLedger {
        var ledger = UsageLedger(owners: owners)
        for (pid, percent) in percentByProcess {
            if let process = processes[pid], let owner = owners[pid] {
                ledger.add(percent, to: owner, part: part(process, owner: owner))
            } else {
                ledger.add(percent, to: .process(name: names[pid] ?? "Process \(pid)", kind: .background))
            }
        }
        if unattributed > 0 {
            ledger.add(unattributed, to: .process(name: "Other GPU work", kind: .system))
        }
        return ledger
    }

    /// Names a process inside its app's row. Commands from outside the bundle
    /// are marked, because those are worth pointing out.
    private static func part(_ process: ProcessIdentity, owner: Owner) -> String? {
        guard case .app(let app) = owner else { return nil }
        let isOutside = !process.path.hasPrefix(app + "/") && ProcessGrouping.kind(of: process.path) == .tool
        return (isOutside ? "cmd:" : "") + process.executable
    }
}
