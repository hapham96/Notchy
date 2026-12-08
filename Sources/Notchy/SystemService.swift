import Foundation
import IOKit.ps

struct SystemStats {
    var cpu: Double = 0                 // 0...1
    var cpuHistory: [Double] = []
    var memUsed: UInt64 = 0
    var memTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    var battery: Int?                   // percent
    var charging = false
    var onAC = false
    var diskFree: Int64 = 0
    var diskTotal: Int64 = 0
    var netDown: Double = 0             // bytes/s
    var netUp: Double = 0
    var thermal: ProcessInfo.ThermalState = .nominal
    var uptime: TimeInterval = 0
}

/// Samples only while the System tab is on screen.
@MainActor
final class SystemService: ObservableObject {
    @Published private(set) var stats = SystemStats()
    private var timer: Timer?
    private var prevTicks: (busy: UInt64, total: UInt64)?
    private var prevNet: (rx: UInt64, tx: UInt64, at: Date)?

    func start() {
        guard timer == nil else { return }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        prevNet = nil
    }

    private func sample() {
        var s = stats

        if let t = Self.cpuTicks() {
            if let p = prevTicks, t.total > p.total {
                s.cpu = Double(t.busy - p.busy) / Double(t.total - p.total)
                s.cpuHistory.append(s.cpu)
                if s.cpuHistory.count > 40 { s.cpuHistory.removeFirst(s.cpuHistory.count - 40) }
            }
            prevTicks = t
        }

        s.memUsed = Self.memoryUsed()

        if let b = Self.battery() {
            s.battery = b.percent; s.charging = b.charging; s.onAC = b.onAC
        }

        if let rv = try? URL(fileURLWithPath: "/").resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            s.diskFree = rv.volumeAvailableCapacityForImportantUsage ?? 0
            s.diskTotal = Int64(rv.volumeTotalCapacity ?? 0)
        }

        let net = Self.netBytes()
        let now = Date()
        if let p = prevNet {
            let dt = now.timeIntervalSince(p.at)
            if dt > 0 {
                s.netDown = net.rx >= p.rx ? Double(net.rx - p.rx) / dt : 0
                s.netUp = net.tx >= p.tx ? Double(net.tx - p.tx) / dt : 0
            }
        }
        prevNet = (net.rx, net.tx, now)

        s.thermal = ProcessInfo.processInfo.thermalState
        s.uptime = ProcessInfo.processInfo.systemUptime
        stats = s
    }

    private static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let user = UInt64(load.cpu_ticks.0), sys = UInt64(load.cpu_ticks.1)
        let idle = UInt64(load.cpu_ticks.2), nice = UInt64(load.cpu_ticks.3)
        return (user + sys + nice, user + sys + nice + idle)
    }

    private static func memoryUsed() -> UInt64 {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        let page = UInt64(vm_kernel_page_size)
        // Roughly Activity Monitor's "Memory Used": app + wired + compressed
        let app = UInt64(vm.internal_page_count) &- UInt64(vm.purgeable_count)
        return (app + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * page
    }

    private static func battery() -> (percent: Int, charging: Bool, onAC: Bool)? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  let cur = d[kIOPSCurrentCapacityKey] as? Int,
                  let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return (cur * 100 / max, charging, onAC)
        }
        return nil
    }

    private static func netBytes() -> (rx: UInt64, tx: UInt64) {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return (0, 0) }
        defer { freeifaddrs(ifap) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let ifa = cur.pointee
            let name = String(cString: ifa.ifa_name)
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               name.hasPrefix("en") || name.hasPrefix("utun") || name.hasPrefix("pdp_ip"),
               let data = ifa.ifa_data {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                rx += UInt64(d.ifi_ibytes)
                tx += UInt64(d.ifi_obytes)
            }
            p = ifa.ifa_next
        }
        return (rx, tx)
    }
}
