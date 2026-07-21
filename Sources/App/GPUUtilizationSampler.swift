import Foundation
import IOKit

/// Reads overall GPU utilization straight from the IORegistry.
///
/// The accelerator publishes `PerformanceStatistics` to any process, so the
/// headline GPU percentage needs no privileged helper at all. The helper is
/// only required for the per-process breakdown, which has no unprivileged
/// equivalent and still has to go through `powermetrics`.
enum GPUUtilizationSampler {
    static func sample() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }

            var unmanagedProperties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(
                service,
                &unmanagedProperties,
                kCFAllocatorDefault,
                0
            ) == KERN_SUCCESS,
                let properties = unmanagedProperties?.takeRetainedValue() as? [String: Any],
                let statistics = properties["PerformanceStatistics"] as? [String: Any] else {
                continue
            }

            // "Device Utilization %" is the aggregate figure Activity Monitor
            // shows; the renderer/tiler numbers track individual GPU stages.
            for key in ["Device Utilization %", "Renderer Utilization %"] {
                if let value = statistics[key] as? NSNumber {
                    return max(0, min(100, value.doubleValue))
                }
            }
        }

        return nil
    }
}
