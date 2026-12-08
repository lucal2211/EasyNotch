import Foundation
import Darwin
import Combine

/// CPU, memory, disk and network numbers for the Tools tab. Only runs while visible.
final class SystemStatsService: ObservableObject {
    struct Stats: Equatable {
        var cpu: Double = 0            // 0...1
        var memoryUsed: Double = 0     // bytes
        var memoryTotal: Double = 0
        var diskFree: Double = 0
        var diskTotal: Double = 0
        var download: Double = 0       // bytes per second
        var upload: Double = 0
    }

    @Published private(set) var stats = Stats()

    private var timer: Timer?
    private var lastTicks: (used: UInt64, total: UInt64)?
    private var lastNetwork: (received: UInt64, sent: UInt64, date: Date)?

    func start() {
        guard timer == nil else { return }
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.update() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func update() {
        var new = stats
        new.cpu = cpuUsage() ?? new.cpu
        (new.memoryUsed, new.memoryTotal) = memory()
        if let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            new.diskFree = Double(values.volumeAvailableCapacityForImportantUsage ?? 0)
            new.diskTotal = Double(values.volumeTotalCapacity ?? 0)
        }
        let (received, sent) = networkBytes()
        let now = Date()
        if let last = lastNetwork {
            let seconds = max(now.timeIntervalSince(last.date), 0.1)
            new.download = Double(received &- last.received) / seconds
            new.upload = Double(sent &- last.sent) / seconds
        }
        lastNetwork = (received, sent, now)
        stats = new
    }

    private func cpuUsage() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        let used = user + system + nice
        let total = used + idle
        defer { lastTicks = (used, total) }
        guard let last = lastTicks, total > last.total else { return nil }
        return Double(used - last.used) / Double(total - last.total)
    }

    private func memory() -> (Double, Double) {
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, total) }
        let page = Double(vm_kernel_page_size)
        // Like Activity Monitor: app memory + wired + compressed
        let used = (Double(stats.internal_page_count) - Double(stats.purgeable_count)
                    + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
        return (used, total)
    }

    private func networkBytes() -> (UInt64, UInt64) {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return (0, 0) }
        defer { freeifaddrs(addresses) }
        var received: UInt64 = 0, sent: UInt64 = 0
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let name = String(cString: current.pointee.ifa_name)
            if current.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
               name.hasPrefix("en"),
               let data = current.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                received += UInt64(data.pointee.ifi_ibytes)
                sent += UInt64(data.pointee.ifi_obytes)
            }
            pointer = current.pointee.ifa_next
        }
        return (received, sent)
    }

    static func bytes(_ value: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
    }

    static func rate(_ value: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file) + "/s"
    }
}
