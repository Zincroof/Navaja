import Darwin
import Foundation
import IOKit

struct SystemSample: Sendable {
    struct Process: Identifiable, Sendable {
        var id: pid_t
        var name: String
        /// 1 is one core fully busy.
        var cpu: Double
        var memory: UInt64
    }

    var cpu = 0.0
    var cores: [Double] = []
    var load = 0.0
    /// 0...1, how hard macOS finds it to free memory.
    var memoryPressure: Double?
    var gpu: Double?
    var memoryUsed: UInt64 = 0
    var memoryTotal: UInt64 = 0
    var swapUsed: UInt64 = 0
    var diskFree: Int64 = 0
    var diskTotal: Int64 = 0
    var bytesIn = 0.0
    var bytesOut = 0.0
    var temperature: Double?
    var fans: [Int] = []
    var uptime: TimeInterval = 0
    var top: [Process] = []
}

struct USBDeviceInfo: Identifiable, Equatable, Sendable {
    var id: UInt64
    var name: String
    var maker: String?
    /// Bits per second the device agreed on.
    var speed: UInt64?
}

/// Reads the Mac's state when asked. It has no timer: the views ask while they are open.
actor SystemSampler {
    static let shared = SystemSampler()

    private var ticks: (busy: UInt64, total: UInt64)?
    private var coreTicks: [(busy: UInt64, total: UInt64)] = []
    private var network: (incoming: UInt64, outgoing: UInt64, at: TimeInterval)?
    private var processes: (times: [pid_t: UInt64], at: UInt64)?
    private lazy var smc = SMC()
    private lazy var sensors = TemperatureSensors()

    func sample() -> SystemSample {
        var sample = SystemSample()
        sample.cpu = cpu()
        sample.cores = cores()
        var load = 0.0
        if getloadavg(&load, 1) == 1 { sample.load = load }
        sample.gpu = gpu()
        memory(&sample)
        disk(&sample)
        (sample.bytesIn, sample.bytesOut) = networkRates()
        sample.temperature = sensors?.hottestChip()
        sample.fans = smc?.fanSpeeds() ?? []
        sample.uptime = Self.uptime()
        sample.top = topProcesses()
        return sample
    }

    /// Only what the menu bar shows.
    func quick(_ stats: Set<MenuBarStat>) -> SystemSample {
        var sample = SystemSample()
        if stats.contains(.processor) { sample.cpu = cpu() }
        if stats.contains(.graphics) { sample.gpu = gpu() }
        if stats.contains(.memory) { memory(&sample) }
        if stats.contains(.disk) { disk(&sample) }
        if stats.contains(.download) || stats.contains(.upload) { (sample.bytesIn, sample.bytesOut) = networkRates() }
        if stats.contains(.temperature) { sample.temperature = sensors?.hottestChip() }
        if stats.contains(.fan) { sample.fans = smc?.fanSpeeds() ?? [] }
        return sample
    }

    // MARK: For the system alerts

    /// Since the last time this was asked.
    func processorLoad() -> Double { cpu() }

    func freeDisk() -> Int64? {
        var sample = SystemSample()
        disk(&sample)
        return sample.diskTotal > 0 ? sample.diskFree : nil
    }

    /// The process that worked the most since the last time this was asked.
    func busiestProcess() -> SystemSample.Process? { topProcesses().first }

    /// Memory of every process of this user, in bytes.
    func memoryUse() -> [pid_t: UInt64] {
        var use: [pid_t: UInt64] = [:]
        for pid in Self.allPIDs() { use[pid] = Self.usage(of: pid)?.ri_phys_footprint }
        return use
    }

    /// macOS itself says memory is short: 1 is normal, 2 a warning, 4 critical.
    static func memoryIsLow() -> Bool {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 && level >= 2
    }

    private func gpu() -> Double? {
        Registry.first("IOAccelerator")
            .flatMap { ($0["PerformanceStatistics"] as? [String: Any])?["Device Utilization %"] as? NSNumber }
            .map { $0.doubleValue / 100 }
    }

    private func disk(_ sample: inout SystemSample) {
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) else { return }
        sample.diskFree = values.volumeAvailableCapacityForImportantUsage ?? 0
        sample.diskTotal = Int64(values.volumeTotalCapacity ?? 0)
    }

    private func cpu() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let idle = UInt64(info.cpu_ticks.2)
        let total = UInt64(info.cpu_ticks.0) + UInt64(info.cpu_ticks.1) + idle + UInt64(info.cpu_ticks.3)
        defer { ticks = (total - idle, total) }
        guard let ticks, total > ticks.total, total - idle >= ticks.busy else { return 0 }
        return Double(total - idle - ticks.busy) / Double(total - ticks.total)
    }

    private func cores() -> [Double] {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var size: mach_msg_type_number_t = 0
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS, let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(size) * vm_size_t(MemoryLayout<integer_t>.size))
        }
        let now = (0..<Int(count)).map { core in
            let at = core * Int(CPU_STATE_MAX)
            let ticks = (0..<Int(CPU_STATE_MAX)).map { UInt64(UInt32(bitPattern: info[at + $0])) }
            let total = ticks.reduce(0, +)
            return (busy: total - ticks[Int(CPU_STATE_IDLE)], total: total)
        }
        defer { coreTicks = now }
        guard coreTicks.count == now.count else { return [] }
        return zip(now, coreTicks).map { now, before in
            now.total > before.total && now.busy >= before.busy ? Double(now.busy - before.busy) / Double(now.total - before.total) : 0
        }
    }

    /// As Activity Monitor counts it: app memory, wired and compressed.
    private func memory(_ sample: inout SystemSample) {
        sample.memoryTotal = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let app = UInt64(stats.internal_page_count) - min(UInt64(stats.internal_page_count), UInt64(stats.purgeable_count))
            sample.memoryUsed = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * UInt64(getpagesize())
        }
        var free: Int32 = 0
        var freeSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_level", &free, &freeSize, nil, 0) == 0, (0...100).contains(free) {
            sample.memoryPressure = 1 - Double(free) / 100
        }
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { sample.swapUsed = swap.xsu_used }
    }

    private func networkRates() -> (Double, Double) {
        // 64-bit counters: getifaddrs wraps at 4 GB.
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return (0, 0) }
        var incoming: UInt64 = 0, outgoing: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let data = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self).ifm_data
                    if Int32(data.ifi_type) == IFT_ETHER {  // Wi-Fi counts as one; loopback and tunnels do not
                        incoming += data.ifi_ibytes
                        outgoing += data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        defer { network = (incoming, outgoing, now) }
        guard let network, now > network.at, incoming >= network.incoming, outgoing >= network.outgoing else { return (0, 0) }
        return (Double(incoming - network.incoming) / (now - network.at), Double(outgoing - network.outgoing) / (now - network.at))
    }

    private static func uptime() -> TimeInterval {
        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 else { return 0 }
        return Date().timeIntervalSince1970 - Double(boot.tv_sec)
    }

    private static func allPIDs() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(0, count)).filter { $0 > 0 }
    }

    private static func usage(of pid: pid_t) -> rusage_info_v4? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? usage : nil
    }

    /// The busiest processes of this user; macOS hides the others' numbers.
    private func topProcesses() -> [SystemSample.Process] {
        let pids = Self.allPIDs()
        guard !pids.isEmpty else { return [] }
        let now = mach_absolute_time()
        var times: [pid_t: UInt64] = [:]
        var found: [SystemSample.Process] = []
        for pid in pids {
            guard let usage = Self.usage(of: pid) else { continue }
            // In mach ticks, as `now` is.
            let time = usage.ri_user_time + usage.ri_system_time
            times[pid] = time
            if let processes, let before = processes.times[pid], time >= before, now > processes.at {
                found.append(.init(id: pid, name: "", cpu: Double(time - before) / Double(now - processes.at),
                                   memory: usage.ri_phys_footprint))
            }
        }
        processes = (times, now)
        return found.sorted { $0.cpu > $1.cpu }.prefix(5).map { process in
            var named = process
            var name = [CChar](repeating: 0, count: 256)
            proc_name(process.id, &name, UInt32(name.count))
            named.name = String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            return named
        }
    }
}

/// Reads of the IO registry.
enum Registry {
    static func all(_ className: String) -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var found: [[String: Any]] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var properties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  var values = properties?.takeRetainedValue() as? [String: Any] else { continue }
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(service, &id)
            values["id"] = id
            found.append(values)
        }
        return found
    }

    static func first(_ className: String) -> [String: Any]? { all(className).first }
}

/// Chargers, cables, the battery and USB devices, as macOS describes them.
enum PowerReader {
    static func battery() -> BatteryInfo? { Registry.first("AppleSmartBattery").flatMap(BatteryInfo.init) }

    static func milliampHoursLeft() -> Double? {
        let raw = Registry.first("AppleSmartBattery") ?? [:], key = "AppleRawCurrentCapacity"
        // Newer macOS versions keep it one level down.
        return ((raw[key] ?? (raw["BatteryData"] as? [String: Any])?[key]) as? NSNumber)?.doubleValue
    }

    static func ports() -> [PortInfo] {
        // The class is named after the port chip: 10 and 11 on M1, others on later Macs.
        let controllers = (10...18).flatMap { Registry.all("AppleTCControllerType\($0)") }
            + Registry.all("AppleHPMInterfaceType10") + Registry.all("AppleHPMInterfaceType11")
            + Registry.all("AppleHPMInterfaceType12") + Registry.all("AppleHPMInterfaceType18")
        guard !controllers.isEmpty else { return [] }
        let sources = Registry.all("IOPortFeaturePowerSource")
        let cables = Registry.all("IOPortTransportComponentCCUSBPDSOPp")
        var seen: Set<String> = []
        return controllers.compactMap { raw in
            let type = (raw["PortType"] as? NSNumber)?.intValue ?? 0
            let number = (raw["PortNumber"] as? NSNumber)?.intValue ?? 0
            let key = "\(type).\(number)"
            guard number > 0, seen.insert(key).inserted else { return nil }
            var port = PortInfo(id: key, name: "\(raw["PortTypeDescription"] as? String ?? "USB-C") \(number)",
                                isConnected: raw["ConnectionActive"] as? Bool ?? false,
                                transports: raw["TransportsActive"] as? [String] ?? [])
            if type == 17 { port.name = "MagSafe" }
            for source in sources where parent(source) == key {
                let options = (source["PowerSourceOptions"] as? NSSet)?.allObjects ?? source["PowerSourceOptions"] as? [Any] ?? []
                port.offered += options.compactMap { ChargerOption($0 as? [String: Any]) }
                port.inUse = ChargerOption(source["WinningPowerSourceOption"] as? [String: Any]) ?? port.inUse
            }
            port.offered = Array(Set(port.offered)).sorted { $0.millivolts < $1.millivolts }
            if let cable = cables.first(where: { parent($0) == key }), let metadata = cable["Metadata"] as? [String: Any] {
                port.cable = CableInfo(vdos: (metadata["VDOs"] as? [Any] ?? []).compactMap { ($0 as? Data).flatMap(CableInfo.word) })
            }
            return port
        }
        .sorted { $0.name < $1.name }
    }

    private static func parent(_ raw: [String: Any]) -> String {
        func number(_ keys: String...) -> Int? { keys.lazy.compactMap { (raw[$0] as? NSNumber)?.intValue }.first }
        let type = number("ParentBuiltInPortType", "ParentPortType") ?? 0
        let index = number("ParentBuiltInPortNumber", "ParentPortNumber") ?? (number("Priority") ?? 0) & 0xFF
        return "\(type).\(index)"
    }

    static func usbDevices() -> [USBDeviceInfo] {
        Registry.all("IOUSBHostDevice").compactMap { raw in
            guard let id = raw["id"] as? UInt64, let name = raw["USB Product Name"] as? String ?? raw["kUSBProductString"] as? String
            else { return nil }
            let speeds: [UInt64] = [1_500_000, 12_000_000, 480_000_000, 5_000_000_000, 10_000_000_000, 20_000_000_000]
            let index = (raw["Device Speed"] as? NSNumber)?.intValue
            let speed = (raw["UsbLinkSpeed"] as? NSNumber)?.uint64Value ?? index.flatMap { speeds.indices.contains($0) ? speeds[$0] : nil }
            return USBDeviceInfo(id: id, name: name.trimmingCharacters(in: .whitespaces),
                                 maker: raw["USB Vendor Name"] as? String ?? raw["kUSBVendorString"] as? String, speed: speed)
        }
        .sorted { $0.name < $1.name }
    }
}

/// Fan speeds, from the system controller.
private final class SMC {
    private let connection: io_connect_t

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return nil }
        self.connection = connection
    }

    deinit { IOServiceClose(connection) }

    func fanSpeeds() -> [Int] {
        guard let count = read("FNum")?.first, count < 8 else { return [] }
        return (0..<Int(count)).compactMap { index in
            guard let bytes = read("F\(index)Ac"), bytes.count == 4 else { return nil }
            let value = Float(bitPattern: bytes.reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
            return value.isFinite && value >= 0 && value < 20000 ? Int(value) : nil
        }
    }

    /// The controller's 80-byte request: key at 0, size at 28, command at 42, value at 48.
    private func read(_ key: String) -> [UInt8]? {
        var request = [UInt8](repeating: 0, count: 80)
        let code = key.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        withUnsafeBytes(of: code) { request.replaceSubrange(0..<4, with: $0) }
        request[42] = 9  // describe the key
        guard let described = call(request) else { return nil }
        let size = Int(described[28])
        guard (1...32).contains(size) else { return nil }
        request.replaceSubrange(28..<32, with: described[28..<32])
        request[42] = 5  // read it
        return call(request).map { Array($0[48..<48 + size]) }
    }

    private func call(_ request: [UInt8]) -> [UInt8]? {
        var answer = [UInt8](repeating: 0, count: 80)
        var size = answer.count
        guard IOConnectCallStructMethod(connection, 2, request, request.count, &answer, &size) == KERN_SUCCESS,
              answer[40] == 0 else { return nil }
        return answer
    }
}

/// The chip's temperature sensors. The calls are private, so a Mac without them shows none.
private final class TemperatureSensors {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias Match = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias Services = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Copy = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double
    private typealias Property = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?

    private let client: AnyObject
    private let sensors: [AnyObject]
    private let copy: Copy
    private let value: Value

    init?() {
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
        }
        guard let create = symbol("IOHIDEventSystemClientCreate", Create.self),
              let match = symbol("IOHIDEventSystemClientSetMatching", Match.self),
              let list = symbol("IOHIDEventSystemClientCopyServices", Services.self),
              let copy = symbol("IOHIDServiceClientCopyEvent", Copy.self),
              let value = symbol("IOHIDEventGetFloatValue", Value.self),
              let property = symbol("IOHIDServiceClientCopyProperty", Property.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        _ = match(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        let all = list(client)?.takeRetainedValue() as [AnyObject]? ?? []
        sensors = all.filter { sensor in
            let name = property(sensor, "Product" as CFString)?.takeRetainedValue() as? String ?? ""
            return name.contains("tdie") || name.contains("SOC MTR") || name.contains("ACC MTR")
        }
        guard !sensors.isEmpty else { return nil }
        self.client = client
        self.copy = copy
        self.value = value
    }

    func hottestChip() -> Double? {
        let type: Int64 = 15  // temperature
        return sensors.compactMap { sensor in
            copy(sensor, type, 0, 0).map { value($0.takeRetainedValue(), Int32(type << 16)) }
        }
        .filter { (1...130).contains($0) }.max()
    }
}
