import Darwin
import Foundation

/// Reads whole-machine CPU ticks and memory use straight from the Mach host APIs. Cheap enough
/// (a few microseconds) to call on the main thread every refresh.
enum SystemReader {
    /// One send right for the life of the app; mach_host_self() leaks a reference per call.
    private static let host = mach_host_self()

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            NSLog("UsageBar: host_statistics(CPU) failed with \(result)")
            return nil
        }
        // Tuple order follows CPU_STATE_USER, CPU_STATE_SYSTEM, CPU_STATE_IDLE, CPU_STATE_NICE.
        let ticks = info.cpu_ticks
        return CPUTicks(user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
    }

    /// Used RAM as a share of physical RAM, counted like Activity Monitor's "Memory Used":
    /// app memory (anonymous pages minus purgeable) + wired + compressed. File cache is excluded.
    static func memoryPercent() -> Double? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            NSLog("UsageBar: host_statistics64(VM) failed with \(result)")
            return nil
        }
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        guard total > 0 else { return nil }
        let appPages = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
        let pages = appPages + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        let used = Double(pages) * Double(vm_kernel_page_size)
        return min(100, max(0, used / total * 100))
    }
}
