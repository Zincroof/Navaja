import Foundation

/// What `networkQuality -c`, the speed test built into macOS, found.
struct SpeedTestResult: Equatable, Sendable {
    /// Bits per second.
    let download: Double
    let upload: Double
    /// Milliseconds to the test server and back.
    let delay: Double?
    /// Bytes the test itself used.
    let used: Int64

    /// nil if the test failed: it then has an error code and no speeds.
    init?(json: Data) {
        guard let all = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              (all["error_code"] as? Int ?? 0) == 0,
              let down = (all["dl_throughput"] as? NSNumber)?.doubleValue, down > 0,
              let up = (all["ul_throughput"] as? NSNumber)?.doubleValue, up > 0 else { return nil }
        download = down
        upload = up
        delay = (all["base_rtt"] as? NSNumber)?.doubleValue
        used = ["dl_bytes_transferred", "ul_bytes_transferred"].reduce(0) { $0 + ((all[$1] as? NSNumber)?.int64Value ?? 0) }
    }

    /// "204 Mbps", "4.6 Mbps", "1.2 Gbps".
    static func speed(_ bits: Double, locale: Locale = .current) -> String {
        let mega = bits / 1_000_000
        let isGiga = mega >= 999.5
        let value = isGiga ? mega / 1000 : mega
        let digits = isGiga || value < 9.95 ? 1 : 0
        return value.formatted(.number.precision(.fractionLength(0...digits)).locale(locale)) + (isGiga ? " Gbps" : " Mbps")
    }
}
