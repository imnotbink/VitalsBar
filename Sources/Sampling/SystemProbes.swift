import Darwin
import Foundation
import IOKit

/// Direct, unprivileged reads of kernel counters. None of these keep state.
enum SystemProbes {
    private static let host = mach_host_self()

    /// mach_absolute_time ticks → nanoseconds (125/3 on Apple Silicon).
    static let nanosecondsPerTick: Double = {
        var info = mach_timebase_info_data_t()
        guard mach_timebase_info(&info) == KERN_SUCCESS, info.denom > 0 else { return 1 }
        return Double(info.numer) / Double(info.denom)
    }()

    static func cpuTicks() -> CPUTicks? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = load.cpu_ticks // user, system, idle, nice
        return CPUTicks(user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
    }

    static func memory() -> MemoryReading? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(host, &pageSize) == KERN_SUCCESS,
              let total: UInt64 = sysctl("hw.memsize", as: UInt64(0)), total > 0 else { return nil }

        let used = MemoryMath.usedBytes(
            internalPages: UInt64(stats.internal_page_count),
            purgeablePages: UInt64(stats.purgeable_count),
            wiredPages: UInt64(stats.wire_count),
            compressorPages: UInt64(stats.compressor_page_count),
            pageSize: UInt64(pageSize)
        )
        let level = sysctl("kern.memorystatus_vm_pressure_level", as: Int32(1)) ?? 1
        let swap = sysctl("vm.swapusage", as: xsw_usage())
        return MemoryReading(
            usedBytes: min(used, total),
            totalBytes: total,
            swapUsedBytes: swap?.xsu_used ?? 0,
            pressure: MemoryPressure(rawValue: level) ?? .normal
        )
    }

    private static func sysctl<Value: BitwiseCopyable>(_ name: String, as initial: Value) -> Value? {
        var value = initial
        var size = MemoryLayout<Value>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0, size == MemoryLayout<Value>.size else { return nil }
        return value
    }

    // MARK: GPU

    struct GPUSnapshot {
        var ticks: UInt64
        /// Keyed by registry entry id, which is never reused while the Mac is on.
        var clients: [UInt64: GPUClient]
        /// "Device Utilization %". Reading it restarts its window for every
        /// program on the Mac, so it is read exactly once per snapshot.
        var deviceUtilization: Double?
    }

    static func gpu() -> GPUSnapshot? {
        let accelerator = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard accelerator != 0 else { return nil }
        defer { IOObjectRelease(accelerator) }

        let statistics = property("PerformanceStatistics", of: accelerator) as? [String: Any]
        let device = (statistics?["Device Utilization %"] as? NSNumber)?.doubleValue

        var clients: [UInt64: GPUClient] = [:]
        var children: io_iterator_t = 0
        if IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &children) == KERN_SUCCESS {
            defer { IOObjectRelease(children) }
            while case let child = IOIteratorNext(children), child != 0 {
                defer { IOObjectRelease(child) }
                var id: UInt64 = 0
                guard let usage = property("AppUsage", of: child) as? [[String: Any]], !usage.isEmpty,
                      let creator = property("IOUserClientCreator", of: child) as? String,
                      let owner = parseCreator(creator),
                      IORegistryEntryGetRegistryEntryID(child, &id) == KERN_SUCCESS else { continue }
                clients[id] = GPUClient(pid: owner.pid, name: owner.name, queues: usage.map {
                    GPUQueue(
                        busy: ($0["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0,
                        lastSubmitted: ($0["lastSubmittedTime"] as? NSNumber)?.uint64Value ?? 0
                    )
                })
            }
        }
        guard device != nil || !clients.isEmpty else { return nil }
        return GPUSnapshot(ticks: mach_absolute_time(), clients: clients, deviceUtilization: device)
    }

    /// Parses "pid 439, WindowServer". The name is cut to 16 characters by macOS.
    private static func parseCreator(_ text: String) -> (pid: Int32, name: String)? {
        guard text.hasPrefix("pid "), let comma = text.firstIndex(of: ","),
              let pid = Int32(text[text.index(text.startIndex, offsetBy: 4)..<comma]) else { return nil }
        return (pid, text[text.index(after: comma)...].trimmingCharacters(in: .whitespaces))
    }

    private static func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
