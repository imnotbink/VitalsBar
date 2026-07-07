import Darwin
import Foundation

final class SystemTelemetrySampler {
    private var previousCounters: CPUCounters?

    func sampleCPUPercent() -> Double? {
        guard let counters = Self.readCPUCounters() else { return nil }
        defer { previousCounters = counters }
        return CPUUsageCalculator.percent(previous: previousCounters, current: counters) ?? 0
    }

    func sampleMemoryPercent() -> Double? {
        Self.readMemoryPercent()
    }

    private static func readCPUCounters() -> CPUCounters? {
        var cpuCount: natural_t = 0
        var infoCount: mach_msg_type_number_t = 0
        var info: processor_info_array_t?

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &info,
            &infoCount
        )

        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            let byteCount = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), byteCount)
        }

        var user: UInt64 = 0
        var system: UInt64 = 0
        var nice: UInt64 = 0
        var idle: UInt64 = 0
        let statesPerCPU = Int(CPU_STATE_MAX)

        for cpu in 0..<Int(cpuCount) {
            let base = cpu * statesPerCPU
            user += UInt64(info[base + Int(CPU_STATE_USER)])
            system += UInt64(info[base + Int(CPU_STATE_SYSTEM)])
            nice += UInt64(info[base + Int(CPU_STATE_NICE)])
            idle += UInt64(info[base + Int(CPU_STATE_IDLE)])
        }

        return CPUCounters(user: user, system: system, nice: nice, idle: idle)
    }

    private static func readMemoryPercent() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, reboundPointer, &count)
            }
        }

        guard result == KERN_SUCCESS else { return nil }

        var pageSize: vm_size_t = 0
        guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else { return nil }

        var totalMemory: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        var mib: [Int32] = [CTL_HW, HW_MEMSIZE]
        guard sysctl(&mib, u_int(mib.count), &totalMemory, &size, nil, 0) == 0 else { return nil }

        return MemoryUsageCalculator.percent(
            totalBytes: totalMemory,
            internalPages: UInt64(stats.internal_page_count),
            wiredPages: UInt64(stats.wire_count),
            compressorPages: UInt64(stats.compressor_page_count),
            pageSize: UInt64(pageSize)
        )
    }
}
