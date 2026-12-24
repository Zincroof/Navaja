import AppKit
import Darwin
import Foundation

/// On-demand private DNS switcher and latency tester.
/// Runs zero background traffic and never polls — only queries when the user clicks "Test Speed"
/// or applies a provider via macOS `networksetup`.
@MainActor
final class DNSPickerService: ObservableObject {
    static let shared = DNSPickerService()

    struct Provider: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        let subtitle: String
        let ipv4: [String]
        let dohURL: String?
        let isNextDNS: Bool

        var testHost: String? { ipv4.first }
    }

    enum LatencyResult: Equatable, Sendable {
        case ms(Int)
        case timeout
    }

    static let presets: [Provider] = [
        Provider(
            id: "automatic",
            name: String(localized: "Automatic (DHCP)"),
            subtitle: String(localized: "Use the DNS of your router or internet provider"),
            ipv4: [],
            dohURL: nil,
            isNextDNS: false
        ),
        Provider(
            id: "cloudflare",
            name: "Cloudflare",
            subtitle: String(localized: "Fast, privacy-first DNS"),
            ipv4: ["1.1.1.1", "1.0.0.1"],
            dohURL: "https://cloudflare-dns.com/dns-query",
            isNextDNS: false
        ),
        Provider(
            id: "cloudflare-security",
            name: "Cloudflare Security",
            subtitle: String(localized: "Blocks malware and phishing"),
            ipv4: ["1.1.1.2", "1.0.0.2"],
            dohURL: "https://security.cloudflare-dns.com/dns-query",
            isNextDNS: false
        ),
        Provider(
            id: "cloudflare-family",
            name: "Cloudflare Family",
            subtitle: String(localized: "Blocks malware and adult content"),
            ipv4: ["1.1.1.3", "1.0.0.3"],
            dohURL: "https://family.cloudflare-dns.com/dns-query",
            isNextDNS: false
        ),
        Provider(
            id: "quad9",
            name: "Quad9",
            subtitle: String(localized: "Swiss non-profit. Blocks malware."),
            ipv4: ["9.9.9.9", "149.112.112.112"],
            dohURL: "https://dns.quad9.net/dns-query",
            isNextDNS: false
        ),
        Provider(
            id: "cira-private",
            name: "Canadian Shield Private",
            subtitle: String(localized: "Canadian. Blocks nothing."),
            ipv4: ["149.112.121.10", "149.112.122.10"],
            dohURL: "https://private.canadianshield.cira.ca/dns-query",
            isNextDNS: false
        ),
        Provider(
            id: "cira-protected",
            name: "Canadian Shield Protected",
            subtitle: String(localized: "Canadian. Blocks malware and phishing."),
            ipv4: ["149.112.121.20", "149.112.122.20"],
            dohURL: "https://protected.canadianshield.cira.ca/dns-query",
            isNextDNS: false
        ),
        Provider(
            id: "cira-family",
            name: "Canadian Shield Family",
            subtitle: String(localized: "Canadian. Blocks malware and adult content."),
            ipv4: ["149.112.121.30", "149.112.122.30"],
            dohURL: "https://family.canadianshield.cira.ca/dns-query",
            isNextDNS: false
        ),
        Provider(
            id: "adguard",
            name: "AdGuard DNS",
            subtitle: String(localized: "Blocks ads, trackers and phishing"),
            ipv4: ["94.140.14.14", "94.140.15.15"],
            dohURL: "https://dns.adguard-dns.com/dns-query",
            isNextDNS: false
        ),
        Provider(
            id: "mullvad-base",
            name: "Mullvad Base",
            subtitle: String(localized: "Keeps no logs. Blocks ads, trackers and malware."),
            ipv4: ["194.242.2.3"],
            dohURL: "https://base.dns.mullvad.net/dns-query",
            isNextDNS: false
        ),
        Provider(
            id: "nextdns",
            name: "NextDNS (Custom Profile)",
            subtitle: String(localized: "Uses your own NextDNS settings. Paste your profile ID."),
            ipv4: ["45.90.28.0", "45.90.30.0"],
            dohURL: nil,
            isNextDNS: true
        )
    ]

    private let nextDNSKey = "navaja.dns.nextDNSProfileID"

    @Published var nextDNSProfileID: String {
        didSet {
            let sanitized = Self.sanitizeProfileID(nextDNSProfileID)
            if sanitized != nextDNSProfileID {
                nextDNSProfileID = sanitized
                return
            }
            UserDefaults.standard.set(sanitized, forKey: nextDNSKey)
        }
    }
    @Published private(set) var availableServices: [String] = []
    @Published var selectedService: String = "Wi-Fi"
    @Published private(set) var currentServers: [String] = []
    @Published private(set) var latencies: [String: LatencyResult] = [:]
    @Published private(set) var isTesting = false
    @Published private(set) var isApplying = false
    @Published private(set) var statusMessage: String?

    private init() {
        let saved = UserDefaults.standard.string(forKey: nextDNSKey) ?? ""
        self.nextDNSProfileID = Self.sanitizeProfileID(saved)
    }

    var nextDNSDoHURL: String? {
        let clean = Self.sanitizeProfileID(nextDNSProfileID)
        guard clean.count >= 4 else { return nil }
        return "https://dns.nextdns.io/\(clean)"
    }

    var nextDNSProfileURL: URL? {
        let clean = Self.sanitizeProfileID(nextDNSProfileID)
        guard clean.count >= 4 else { return nil }
        return URL(string: "https://apple.nextdns.io/?profile=\(clean)")
    }

    var fastestProviderID: String? {
        latencies
            .compactMap { id, result -> (String, Int)? in
                guard case .ms(let value) = result else { return nil }
                return (id, value)
            }
            .min(by: { $0.1 < $1.1 })?
            .0
    }

    func refreshServices() {
        let preferred = selectedService
        Task.detached(priority: .utility) {
            let services = Self.listNetworkServices()
            let chosen = services.contains(preferred) ? preferred : (services.first ?? "Wi-Fi")
            let current = Self.readDNSServers(service: chosen)
            await MainActor.run {
                self.availableServices = services
                self.selectedService = chosen
                self.currentServers = current
            }
        }
    }

    func refreshCurrentDNS() {
        let service = selectedService
        Task.detached(priority: .utility) {
            let current = Self.readDNSServers(service: service)
            await MainActor.run {
                guard self.selectedService == service else { return }
                self.currentServers = current
            }
        }
    }

    func apply(_ provider: Provider) {
        guard !isApplying else { return }
        if provider.isNextDNS {
            guard let url = nextDNSProfileURL else {
                statusMessage = String(localized: "Enter your NextDNS profile ID first, such as a1b2c3.")
                return
            }
            NSWorkspace.shared.open(url)
            statusMessage = String(localized: "Opened the NextDNS profile \(nextDNSProfileID).")
            return
        }

        let service = selectedService
        let servers = provider.ipv4
        isApplying = true
        statusMessage = String(localized: "Switching \(service) to \(provider.name)…")

        Task.detached(priority: .userInitiated) {
            let args = ["-setdnsservers", service] + (servers.isEmpty ? ["Empty"] : servers)
            let ok = Self.runCommand("/usr/sbin/networksetup", arguments: args).status == 0
            let updated = Self.readDNSServers(service: service)
            await MainActor.run {
                self.isApplying = false
                self.currentServers = updated
                self.statusMessage = ok
                    ? "\(service) now uses \(provider.name)."
                    : "macOS did not allow the change on \(service). Change it in System Settings."
            }
        }
    }

    func copyDoHURL(for provider: Provider) {
        let urlString = provider.isNextDNS ? nextDNSDoHURL : provider.dohURL
        guard let urlString else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(urlString, forType: .string)
        statusMessage = String(localized: "Copied the encrypted DNS address of \(provider.name).")
    }

    func runSpeedTest() {
        guard !isTesting, OnlineNotice.dnsTest.accept() else { return }
        isTesting = true
        latencies = [:]
        statusMessage = String(localized: "Testing speed…")

        let targets = Self.presets.compactMap { preset -> (String, String)? in
            guard let host = preset.testHost else { return nil }
            return (preset.id, host)
        }

        Task.detached(priority: .utility) {
            var results: [String: LatencyResult] = [:]
            await withTaskGroup(of: (String, LatencyResult).self) { group in
                for (id, host) in targets {
                    group.addTask {
                        let result = Self.measureTCP53Latency(host: host, timeoutMs: 1200)
                        return (id, result)
                    }
                }
                for await (id, result) in group {
                    results[id] = result
                }
            }
            let finalResults = results
            await MainActor.run {
                self.latencies = finalResults
                self.isTesting = false
                if let fastestID = self.fastestProviderID,
                   let fastest = Self.presets.first(where: { $0.id == fastestID }),
                   case .ms(let ms) = finalResults[fastestID] {
                    self.statusMessage = String(localized: "Fastest: \(fastest.name) (\(ms) ms).")
                } else {
                    self.statusMessage = String(localized: "No DNS service answered. Check your internet connection.")
                }
            }
        }
    }

    nonisolated static func sanitizeProfileID(_ raw: String) -> String {
        String(raw.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(12))
    }

    private nonisolated static func listNetworkServices() -> [String] {
        let output = runCommand("/usr/sbin/networksetup", arguments: ["-listallnetworkservices"]).stdout
        return output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("An asterisk") && !$0.hasPrefix("*") }
    }

    private nonisolated static func readDNSServers(service: String) -> [String] {
        let output = runCommand("/usr/sbin/networksetup", arguments: ["-getdnsservers", service]).stdout
        let lines = output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if lines.first?.localizedCaseInsensitiveContains("aren't any DNS") == true {
            return []
        }
        return lines
    }

    private nonisolated static func measureTCP53Latency(host: String, timeoutMs: Int32) -> LatencyResult {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(53).bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else {
            return .timeout
        }

        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return .timeout }
        defer { close(sock) }

        let flags = fcntl(sock, F_GETFL, 0)
        guard flags >= 0, fcntl(sock, F_SETFL, flags | O_NONBLOCK) == 0 else {
            return .timeout
        }

        let start = DispatchTime.now().uptimeNanoseconds
        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                connect(sock, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if connectResult == 0 {
            let elapsed = Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            return .ms(max(1, elapsed))
        }

        guard errno == EINPROGRESS else { return .timeout }

        var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
        let deadline = start + UInt64(max(timeoutMs, 1)) * 1_000_000
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else { return .timeout }
            let remainingMs = Int32(max(1, (deadline - now) / 1_000_000))
            let polled = poll(&pfd, 1, remainingMs)
            if polled > 0 { break }
            if polled == 0 { return .timeout }
            if errno != EINTR { return .timeout }
        }

        var soError: Int32 = 0
        var errLen = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &errLen) == 0, soError == 0 else {
            return .timeout
        }

        let elapsed = Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        return .ms(max(1, elapsed))
    }

    private nonisolated static func runCommand(_ executable: String, arguments: [String]) -> (status: Int32, stdout: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let text = String(data: data, encoding: .utf8) ?? ""
            return (process.terminationStatus, text)
        } catch {
            return (-1, "")
        }
    }
}
