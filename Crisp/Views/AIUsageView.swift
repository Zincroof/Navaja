import SwiftUI

/// Local-first AI Usage Tracker dashboard and settings sheet.
struct AIUsageView: View {
    @ObservedObject private var service = AIUsageService.shared
    @State private var openAIKeyInput = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                SheetHeader(
                    title: "AI Usage Tracker",
                    detail: "Reads local Claude Code and Codex CLI logs first. Goes online only if you turn it on."
                )
                Spacer()
                Button {
                    service.refreshNow()
                } label: {
                    if service.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(service.isRefreshing)
            }

            HStack(spacing: 12) {
                statCard(
                    title: "Today",
                    tokens: AIUsageCore.formatTokens(service.summary.todayTokens),
                    cost: AIUsageCore.formatUSD(service.summary.todayCostUSD),
                    progress: service.summary.budgetProgress(dailyLimitUSD: service.config.dailyBudgetUSD),
                    budgetLabel: "of \(AIUsageCore.formatUSD(service.config.dailyBudgetUSD)) daily"
                )
                statCard(
                    title: "Last 30 Days",
                    tokens: AIUsageCore.formatTokens(service.summary.monthTokens),
                    cost: AIUsageCore.formatUSD(service.summary.monthCostUSD),
                    progress: service.summary.monthlyProgress(monthlyLimitUSD: service.config.monthlyBudgetUSD),
                    budgetLabel: "of \(AIUsageCore.formatUSD(service.config.monthlyBudgetUSD)) monthly"
                )
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Costs are estimates at API prices (December 2026). Subscription plans aren't billed this way.")
                if !service.summary.unknownModels.isEmpty {
                    Text("Cost unknown for: \(service.summary.unknownModels.joined(separator: ", "))")
                        .lineLimit(2)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("By Tool (30 Days)")
                    .font(.subheadline.weight(.semibold))
                if service.summary.byProvider.isEmpty {
                    Text(service.isRefreshing ? "Reading your logs…" : "No local AI session logs found yet. Click Refresh after using Claude Code or Codex CLI.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                } else {
                    ForEach(service.summary.byProvider) { item in
                        HStack(spacing: 10) {
                            Image(systemName: item.provider.symbol)
                                .foregroundStyle(.tint)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.provider.rawValue).font(.subheadline.weight(.medium))
                                Text("In \(AIUsageCore.formatTokens(item.inputTokens)) · Out \(AIUsageCore.formatTokens(item.outputTokens)) · Cache \(AIUsageCore.formatTokens(item.cacheTokens))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(item.hasKnownCost ? AIUsageCore.formatUSD(item.estimatedCostUSD) : "-")
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            Form {
                Section("Sources & Budgets") {
                    Toggle("Track in background", isOn: $service.config.isEnabled)
                    Toggle("Scan local Claude Code logs (~/.claude)", isOn: $service.config.scanClaudeLocal)
                    Toggle("Scan local Codex CLI logs (~/.codex)", isOn: $service.config.scanCodexLocal)
                    HStack {
                        Text("Daily budget ($)")
                        Spacer()
                        TextField("", value: $service.config.dailyBudgetUSD, format: .number, prompt: Text(verbatim: "10"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                    }
                    HStack {
                        Text("Monthly budget ($)")
                        Spacer()
                        TextField("", value: $service.config.monthlyBudgetUSD, format: .number, prompt: Text(verbatim: "100"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                    }
                }

                Section("Optional Online API Sync") {
                    Toggle("Allow online API spend sync (off by default)", isOn: Binding(get: { service.config.allowOnlineSync }, set: { service.setOnlineSync($0) }))
                    if service.config.allowOnlineSync {
                        HStack {
                            SecureField(service.hasOpenAIKey ? "OpenAI Admin Key saved in Keychain" : "OpenAI Admin API Key (optional)", text: $openAIKeyInput)
                            Button("Save") {
                                service.saveOpenAIKey(openAIKeyInput)
                                openAIKeyInput = ""
                            }
                            if service.hasOpenAIKey {
                                Button("Clear", role: .destructive) {
                                    service.saveOpenAIKey("")
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            if let msg = service.statusMessage {
                Text(verbatim: msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 540, height: 560)
        .onAppear {
            if service.summary.updatedAt == nil && !service.isRefreshing {
                service.refreshNow()
            }
        }
    }

    private func statCard(title: String, tokens: String, cost: String, progress: Double, budgetLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(cost).font(.title2.monospacedDigit().weight(.semibold))
                Spacer()
                Text("\(tokens) tok").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressView(value: progress)
                .tint(progress >= 1.0 ? .red : (progress >= 0.8 ? .orange : .accentColor))
            Text(budgetLabel).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
