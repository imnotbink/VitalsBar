import AppKit

/// Turns raw process names into something a person can recognize:
/// real apps get their icon and display name, common system daemons get a
/// plain-English description, helpers are attributed to their parent app.
enum ProcessResolver {
    struct Resolved {
        var title: String
        var caption: String?
        var icon: NSImage?
    }

    static func resolve(name: String, pid: pid_t?) -> Resolved {
        if let pid, pid > 0, let app = NSRunningApplication(processIdentifier: pid) {
            return Resolved(title: app.localizedName ?? name, caption: nil, icon: appIcon(app.icon))
        }

        if let description = knownSystemProcesses[name] {
            return Resolved(title: name, caption: description, icon: nil)
        }

        if let parent = helperParentApp(for: name) {
            return Resolved(
                title: name,
                caption: "Part of \(parent.localizedName ?? "another app")",
                icon: appIcon(parent.icon)
            )
        }

        return Resolved(title: name, caption: "Background system process", icon: nil)
    }

    private static func appIcon(_ icon: NSImage?) -> NSImage? {
        guard let icon, let copy = icon.copy() as? NSImage else { return nil }
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }

    /// "Google Chrome Helper (Renderer)" → the running "Google Chrome" app, if any.
    private static func helperParentApp(for name: String) -> NSRunningApplication? {
        guard let range = name.range(of: " Helper") else { return nil }
        let parentName = String(name[..<range.lowerBound])
        guard !parentName.isEmpty else { return nil }
        return NSWorkspace.shared.runningApplications.first { $0.localizedName == parentName }
    }

    private static let knownSystemProcesses: [String: String] = [
        "kernel_task": "macOS core system (memory, drivers, thermals)",
        "launchd": "Starts and manages system services",
        "WindowServer": "Draws everything on your screen",
        "loginwindow": "Manages your login session",
        "mds": "Spotlight search indexing",
        "mds_stores": "Spotlight search indexing",
        "mdworker": "Spotlight search indexing",
        "mdworker_shared": "Spotlight search indexing",
        "corespotlightd": "Spotlight search indexing",
        "Spotlight": "Spotlight search",
        "coreaudiod": "Handles all audio playback and recording",
        "bluetoothd": "Manages Bluetooth devices",
        "backupd": "Time Machine backups",
        "cloudd": "iCloud sync",
        "bird": "iCloud Drive file sync",
        "photoanalysisd": "Analyzes your Photos library",
        "photolibraryd": "Manages your Photos library",
        "mediaanalysisd": "Analyzes photos and videos for search",
        "com.apple.WebKit.WebContent": "A web page open in Safari",
        "com.apple.WebKit.GPU": "Safari graphics rendering",
        "com.apple.WebKit.Networking": "Safari network activity",
        "trustd": "Verifies security certificates",
        "securityd": "macOS security services",
        "softwareupdated": "Checks for macOS updates",
        "sysmond": "System activity monitoring",
        "powerd": "Power and sleep management",
        "thermalmonitord": "Monitors device temperature",
        "cfprefsd": "Stores app preferences",
        "distnoted": "Delivers notifications between apps",
        "apsd": "Apple push notifications",
        "logd": "System logging",
        "syslogd": "System logging",
        "MTLCompilerService": "Compiles graphics shaders",
        "VTDecoderXPCService": "Hardware video decoding",
        "VTEncoderXPCService": "Hardware video encoding",
        "AMPDeviceDiscoveryAgent": "Looks for nearby Apple devices",
        "spindump": "Diagnoses unresponsive apps",
        "ReportCrash": "Collects crash reports",
    ]
}
