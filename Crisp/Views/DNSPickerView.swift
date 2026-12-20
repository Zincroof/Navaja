import SwiftUI

/// Compact modal sheet for choosing a private DNS provider, pasting a custom NextDNS
/// profile ID, and running an on-demand speed test. Zero background traffic.
struct DNSPickerView: View {
    @ObservedObject private var dns = DNSPickerService.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Private DNS")
                        .font(.title3.weight(.semibold))
                    Text("Choose a privacy-first resolver, add your NextDNS ID, or test which is fastest.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 10) {
                if !dns.availableServices.isEmpty {
                    Picker("Interface", selection: $dns.selectedService) {
                        ForEach(dns.availableServices, id: \.self) { service in
                            Text(verbatim: service).tag(service)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 190)
                    .onChange(of: dns.selectedService) { _, _ in
                        dns.refreshCurrentDNS()
                    }
                }
                Text(dns.currentServers.isEmpty ? "Current: Automatic (DHCP)" : "Current: \(dns.currentServers.joined(separator: ", "))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button(dns.isTesting ? "Testing…" : "Test Speed") {
                    dns.runSpeedTest()
                }
                .disabled(dns.isTesting)
            }

            List(DNSPickerService.presets) { provider in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(provider.name)
                                    .font(.body.weight(.medium))
                                if dns.fastestProviderID == provider.id {
                                    Text("Fastest")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Color.green.opacity(0.18), in: Capsule())
                                        .foregroundStyle(.green)
                                }
                            }
                            Text(provider.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if let result = dns.latencies[provider.id] {
                            latencyBadge(result)
                        }

                        if provider.dohURL != nil || (provider.isNextDNS && dns.nextDNSDoHURL != nil) {
                            Button("DoH") {
                                dns.copyDoHURL(for: provider)
                            }
                            .controlSize(.small)
                            .help("Copy encrypted DNS-over-HTTPS URL")
                        }

                        Button(provider.isNextDNS ? "Install Profile" : "Apply") {
                            dns.apply(provider)
                        }
                        .controlSize(.small)
                        .disabled(dns.isApplying || (provider.isNextDNS && dns.nextDNSProfileURL == nil))
                    }

                    if provider.isNextDNS {
                        HStack(spacing: 8) {
                            TextField("Paste NextDNS profile ID (e.g. a1b2c3)", text: $dns.nextDNSProfileID)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption.monospaced())
                                .frame(maxWidth: 260)
                            if let doh = dns.nextDNSDoHURL {
                                Text(verbatim: doh)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    } else if !provider.ipv4.isEmpty {
                        Text(verbatim: provider.ipv4.joined(separator: " · "))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)

            HStack {
                if let status = dns.statusMessage {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Connect latency (TCP/53) is measured only when you click Test Speed. Zero background queries.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(18)
        .frame(width: 640, height: 500)
        .onAppear {
            dns.refreshServices()
        }
    }

    @ViewBuilder private func latencyBadge(_ result: DNSPickerService.LatencyResult) -> some View {
        switch result {
        case .ms(let value):
            Text(verbatim: "\(value) ms")
                .font(.caption.monospacedDigit())
                .foregroundStyle(value < 35 ? .green : (value < 80 ? .secondary : .orange))
        case .timeout:
            Text("Timeout")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
