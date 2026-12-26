/// Plain-English descriptions of macOS processes that turn up in the lists.
/// Longer ones don't fit on a row, so keep them within `maxLength`.
enum ProcessNotes {
    static let maxLength = 26
    static var all: [String] { Array(notes.values) }

    static func note(for name: String) -> String? { notes[name] }

    private static let notes: [String: String] = [
        "Other GPU work": "Not reported per app",
        "Other processes": "Not listed by macOS",

        // Core system
        "kernel_task": "macOS core and drivers",
        "launchd": "Starts system services",
        "WindowServer": "Draws your whole screen",
        "loginwindow": "Your login session",
        "logd": "System logging",
        "cron": "Runs scheduled jobs",
        "sshd": "Remote login",
        "sshd-session": "Remote login session",
        "syslogd": "System logging",
        "powerd": "Power and sleep",
        "thermalmonitord": "Watches temperature",
        "PerfPowerServices": "Records battery use",
        "sysmond": "Feeds Activity Monitor",
        "runningboardd": "Manages running apps",
        "launchservicesd": "Tracks running apps",
        "dasd": "Plans background work",
        "cfprefsd": "Stores app preferences",
        "distnoted": "Messages between apps",
        "fseventsd": "Tracks file changes",
        "opendirectoryd": "Looks up user accounts",
        "com.apple.AppleUserHIDDrivers": "Keyboard, mouse, trackpad",
        "com.apple.DriverKit-AppleBCMWLAN": "Wi-Fi hardware driver",

        // Interface
        "Finder": "Files and the desktop",
        "Dock": "Dock and Mission Control",
        "ControlCenter": "Menu bar controls",
        "MenuBarAgent": "Runs the menu bar",
        "SystemUIServer": "Menu bar extras",
        "WindowManager": "Window tiling",
        "NotificationCenter": "Notifications and widgets",
        "usernoted": "Delivers notifications",
        "iconservicesagent": "Creates app and file icons",
        "corebrightnessd": "Display brightness",

        // Search, photos, intelligence
        "Spotlight": "Indexes files for search",
        "photoanalysisd": "Analyzes your photos",
        "photolibraryd": "Manages your photo library",
        "mediaanalysisd": "Analyzes photos and video",
        "duetexpertd": "Personalized suggestions",
        "coreduetd": "Learns usage patterns",
        "contextstored": "Learns usage patterns",
        "BiomeAgent": "Learns usage patterns",
        "corespeechd": "Listens for Siri",
        "intelligenceplatformd": "Analyzes your content",
        "knowledgeconstructiond": "Analyzes your content",
        "modelcatalogd": "Manages AI models",
        "modelmanagerd": "Manages AI models",
        "TGOnDeviceInferenceProviderService": "Runs Apple Intelligence",

        // Sound, video, graphics
        "coreaudiod": "Plays all sound",
        "mediaremoted": "Now Playing, media keys",
        "replayd": "Screen recording",
        "MTLCompilerService": "Compiles graphics shaders",
        "VTDecoderXPCService": "Plays video for an app",
        "VTEncoderXPCService": "Encodes video for an app",
        "com.apple.WebKit.WebContent": "A web page or web view",
        "com.apple.WebKit.GPU": "Draws web pages",
        "com.apple.WebKit.Networking": "Loads web pages",

        // Network and sync
        "airportd": "Manages Wi-Fi",
        "bluetoothd": "Manages Bluetooth devices",
        "mDNSResponder": "Looks up network names",
        "symptomsd": "Network diagnostics",
        "nsurlsessiond": "Background downloads",
        "apsd": "Apple push notifications",
        "identityservicesd": "iMessage and FaceTime",
        "sharingd": "AirDrop and Handoff",
        "cloudd": "iCloud sync",
        "bird": "iCloud Drive file sync",
        "fileproviderd": "Syncs cloud folders",
        "locationd": "Location Services",
        "AMPDeviceDiscoveryAgent": "Finds iPhones and iPads",

        // Security and upkeep
        "securityd": "Keychain and security",
        "trustd": "Checks certificates",
        "tccd": "Checks app permissions",
        "syspolicyd": "Checks apps are safe",
        "XprotectService": "Scans for malware",
        "backgroundtaskmanagementd": "Manages login items",
        "softwareupdated": "Checks for macOS updates",
        "mobileassetd": "Downloads macOS extras",
        "backupd": "Time Machine backups",
        "analyticsd": "Collects usage data",
        "spindump": "Diagnoses frozen apps",
        "ReportCrash": "Collects crash reports",
    ]
}
