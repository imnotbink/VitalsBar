import Darwin
import Foundation

/// Reads the process table. Not thread safe: owned by the sampling queue.
final class ProcessTable {
    private struct Key: Hashable {
        var pid: Int32
        var startedAt: Int64
        /// Changes when a process replaces itself with another program.
        var command: UInt64
    }

    private var known: [Key: ProcessIdentity] = [:]

    func reset() { known = [:] }

    func snapshot() -> ProcessSnapshot {
        let processes = identities()
        var cpu: [Int32: UInt64] = [:]
        var children: [Int32: UInt64] = [:]
        var footprint: [Int32: UInt64] = [:]
        for pid in processes.keys {
            guard let usage = Self.resourceUsage(of: pid) else { continue } // another user's process
            cpu[pid] = usage.ri_user_time + usage.ri_system_time
            children[pid] = usage.ri_child_user_time + usage.ri_child_system_time
            footprint[pid] = usage.ri_phys_footprint
        }
        var coalitions: [UInt64: UInt64] = [:]
        var ages: [UInt64: UInt64] = [:]
        for id in Set(processes.values.lazy.map(\.coalition)) where id != 0 {
            guard let usage = Self.coalitionTicks(id) else { continue }
            coalitions[id] = usage.cpu
            ages[id] = usage.age
        }
        return ProcessSnapshot(
            ticks: mach_absolute_time(),
            wallMicroseconds: Int64(Date().timeIntervalSince1970 * 1_000_000),
            processes: processes, cpuTicks: cpu, childTicks: children, footprint: footprint,
            coalitionTicks: coalitions, coalitionAge: ages
        )
    }

    private func identities() -> [Int32: ProcessIdentity] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        let stride = MemoryLayout<kinfo_proc>.stride
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return [:] }
        var table = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
        size = table.count * stride
        guard sysctl(&mib, 3, &table, &size, nil, 0) == 0 else { return [:] }

        var result: [Int32: ProcessIdentity] = [:]
        var stillRunning: [Key: ProcessIdentity] = [:]
        for info in table.prefix(size / stride) {
            let pid = info.kp_proc.p_pid
            let start = info.kp_proc.p_un.__p_starttime
            let startedAt = Int64(start.tv_sec) * 1_000_000 + Int64(start.tv_usec)
            var name = info.kp_proc.p_comm
            let command = withUnsafeBytes(of: &name) { bytes in
                bytes.reduce(UInt64(5381)) { $0 &* 33 &+ UInt64($1) }
            }
            let key = Key(pid: pid, startedAt: startedAt, command: command)

            let identity: ProcessIdentity
            if var cached = known[key] {
                cached.parent = info.kp_eproc.e_ppid // changes when the parent exits
                identity = cached
            } else {
                let shortName = withUnsafeBytes(of: &name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                identity = ProcessIdentity(
                    pid: pid, parent: info.kp_eproc.e_ppid, startedAt: startedAt,
                    path: pid == 0 ? "kernel_task" : Self.path(of: pid) ?? shortName,
                    coalition: Self.coalition(of: pid)
                )
            }
            stillRunning[key] = identity
            result[pid] = identity
        }
        known = stillRunning
        return result
    }

    private static func path(of pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    private static func resourceUsage(of pid: Int32) -> rusage_info_v4? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? usage : nil
    }

    // MARK: Coalitions
    // Neither call is in the public headers. Both are checked at run time, and
    // grouping still works, less precisely, without them.

    private static func coalition(of pid: Int32) -> UInt64 {
        guard pid != 0 else { return 1 }
        var ids = [UInt64](repeating: 0, count: 5)
        let size = Int32(ids.count * MemoryLayout<UInt64>.size)
        let coalitionInfoFlavor: Int32 = 20 // PROC_PIDCOALITIONINFO
        return proc_pidinfo(pid, coalitionInfoFlavor, 0, &ids, size) >= 16 ? ids[0] : 0
    }

    private typealias CoalitionUsage = @convention(c) (UInt64, UnsafeMutableRawPointer, Int) -> Int32
    private static let coalitionUsage: CoalitionUsage? = {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        return dlsym(defaultHandle, "coalition_info_resource_usage").map { unsafeBitCast($0, to: CoalitionUsage.self) }
    }()

    private static func coalitionTicks(_ id: UInt64) -> (cpu: UInt64, age: UInt64)? {
        guard let coalitionUsage else { return nil }
        var fields = [UInt64](repeating: 0, count: 64)
        guard coalitionUsage(id, &fields, fields.count * MemoryLayout<UInt64>.size) == 0 else { return nil }
        // tasks started, tasks exited, time with members (ns), CPU time (ticks)
        return (fields[3], UInt64(Double(fields[2]) / SystemProbes.nanosecondsPerTick))
    }
}

/// Names and flags from Info.plist files, read once per app.
final class BundleFactsCache {
    private var facts: [String: BundleFacts] = [:]

    func callAsFunction(_ path: String) -> BundleFacts {
        if let cached = facts[path] { return cached }
        let fresh = Self.read(path)
        facts[path] = fresh
        return fresh
    }

    private static func read(_ path: String) -> BundleFacts {
        let bundle = Bundle(url: URL(fileURLWithPath: path))
        let info = bundle?.infoDictionary ?? [:]
        let localized = bundle?.localizedInfoDictionary ?? [:]
        let fileName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let blank = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        let name = [
            localized["CFBundleDisplayName"], info["CFBundleDisplayName"],
            localized["CFBundleName"], info["CFBundleName"],
        ]
        .compactMap { ($0 as? String)?.trimmingCharacters(in: blank) }
        .first { !$0.isEmpty } ?? fileName

        let background = info["LSBackgroundOnly"]
        let isBackgroundOnly = (background as? NSNumber)?.boolValue
            ?? (background as? String).map { ["1", "yes", "true"].contains($0.lowercased()) } ?? false
        return BundleFacts(name: name, identifier: bundle?.bundleIdentifier, isBackgroundOnly: isBackgroundOnly)
    }
}

/// Memory of processes that belong to other users, WindowServer above all.
/// macOS only tells `top`, which costs about half a second of CPU, so this runs
/// rarely and only while the Memory list is on screen.
enum SystemMemoryProbe {
    static func run() -> [Int32: UInt64]? {
        let top = Process()
        top.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        top.arguments = ["-l", "1", "-stats", "pid,mem"]
        top.standardInput = FileHandle.nullDevice
        top.standardError = FileHandle.nullDevice
        let output = Pipe()
        top.standardOutput = output
        guard (try? top.run()) != nil else { return nil }

        let watchdog = DispatchWorkItem { if top.isRunning { top.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 10, execute: watchdog)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        top.waitUntilExit()
        watchdog.cancel()
        guard top.terminationStatus == 0 else { return nil }
        return TopOutput.memory(String(decoding: data, as: UTF8.self))
    }
}
