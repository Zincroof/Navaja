import AppKit
import SwiftUI
#if canImport(Translation)
import Translation
#endif

/// 100% on-device private translation sheet powered by Apple's native Translation framework (macOS 15+).
/// History stays strictly in memory for the current session and is never written to disk.
struct PrivateTranslateView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var sourceCode = PrivateTranslateCore.autoCode
    @State private var targetCode = "es"
    @State private var inputText = ""
    @State private var outputText = ""
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var isTranslating = false
    @State private var copied = false
    @State private var history: [PrivateTranslateCore.HistoryItem] = []
    @State private var triggerID = 0

    private var detectedCode: String? {
        guard sourceCode == PrivateTranslateCore.autoCode else { return nil }
        return PrivateTranslateCore.detectLanguage(for: inputText)
    }

    private var characterCount: Int {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            languageBar
            inputPane
            actionRow
            outputPane
            if !history.isEmpty {
                historySection
            }
            footer
        }
        .padding(16)
        .frame(width: 520)
        .onDisappear {
            inputText = ""
            outputText = ""
            history.removeAll()
        }
        .modifier(TranslationRunnerModifier(
            triggerID: triggerID,
            sourceCode: sourceCode,
            targetCode: targetCode,
            inputText: inputText,
            onStart: {
                isTranslating = true
                errorMessage = nil
                statusMessage = nil
            },
            onResult: { translated, requestedText, resolvedSource, resolvedTarget in
                outputText = translated
                isTranslating = false
                let item = PrivateTranslateCore.HistoryItem(
                    sourceText: requestedText,
                    translatedText: translated,
                    sourceCode: resolvedSource,
                    targetCode: resolvedTarget
                )
                history = PrivateTranslateCore.appendHistory(item, to: history)
            },
            onError: { message in
                isTranslating = false
                errorMessage = message
            }
        ))
    }

    private var header: some View {
        HStack {
            Label("Private Translate", systemImage: "translate")
                .font(.headline)
            Spacer()
            Text("On-device · Zero cloud")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }

    private var languageBar: some View {
        HStack(spacing: 8) {
            Picker("From", selection: $sourceCode) {
                Text("Auto-detect").tag(PrivateTranslateCore.autoCode)
                Divider()
                ForEach(PrivateTranslateCore.supportedLanguages) { lang in
                    Text(lang.name).tag(lang.code)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)

            Button {
                let swapped = PrivateTranslateCore.swapCodes(
                    source: sourceCode,
                    target: targetCode,
                    detected: detectedCode
                )
                sourceCode = swapped.source
                targetCode = swapped.target
                if !outputText.isEmpty {
                    let previousInput = inputText
                    inputText = outputText
                    outputText = previousInput
                }
            } label: {
                Image(systemName: "arrow.left.arrow.right")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel("Swap languages")

            Picker("To", selection: $targetCode) {
                ForEach(PrivateTranslateCore.supportedLanguages) { lang in
                    Text(lang.name).tag(lang.code)
                }
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
        }
    }

    private var inputPane: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $inputText)
                    .font(.body)
                    .frame(height: 100)
                    .padding(6)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12))
                    )
                if inputText.isEmpty {
                    Text("Type or paste text to translate offline…")
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
            }
            HStack(spacing: 8) {
                if let detectedCode {
                    Text("Detected: \(PrivateTranslateCore.displayName(for: detectedCode))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(characterCount)/\(PrivateTranslateCore.maxCharacters)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(characterCount > PrivateTranslateCore.maxCharacters ? .red : .secondary)
                Button("Paste") {
                    if let pasted = NSPasteboard.general.string(forType: .string) {
                        inputText = pasted
                    }
                }
                .controlSize(.mini)
                if !inputText.isEmpty {
                    Button("Clear") {
                        inputText = ""
                        outputText = ""
                        errorMessage = nil
                    }
                    .controlSize(.mini)
                }
            }
        }
    }

    private var actionRow: some View {
        HStack {
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            } else if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if #unavailable(macOS 15.0) {
                Text("Offline translation requires macOS 15+. Language detection works on macOS 14.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                triggerID &+= 1
            } label: {
                if isTranslating {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Translating…")
                    }
                } else {
                    Text("Translate")
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!PrivateTranslateCore.canTranslate(text: inputText) || isTranslating)
        }
    }

    private var outputPane: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView {
                Text(outputText.isEmpty ? "Translation appears here" : outputText)
                    .font(.body)
                    .foregroundStyle(outputText.isEmpty ? .tertiary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(10)
            }
            .frame(height: 100)
            .background(Color.primary.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1))
            )

            HStack {
                Spacer()
                Button(copied ? "Copied" : "Copy Translation") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(outputText, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copied = false
                    }
                }
                .controlSize(.small)
                .disabled(outputText.isEmpty)
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("This session")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { history.removeAll() }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(history.prefix(5)) { item in
                        Button {
                            inputText = item.sourceText
                            outputText = item.translatedText
                            sourceCode = item.sourceCode
                            targetCode = item.targetCode
                        } label: {
                            HStack(spacing: 6) {
                                Text("\(item.sourceCode) → \(item.targetCode)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                Text(item.sourceText)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Text(item.translatedText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 3)
                            .padding(.horizontal, 6)
                            .background(Color.primary.opacity(0.03))
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 110)
        }
    }

    private var footer: some View {
        HStack {
            Image(systemName: "lock.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Apple on-device Translation packs · Never sent to any server · Session history clears on close")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct TranslationRunnerModifier: ViewModifier {
    let triggerID: Int
    let sourceCode: String
    let targetCode: String
    let inputText: String
    let onStart: () -> Void
    let onResult: (String, String, String, String) -> Void
    let onError: (String) -> Void

    @State private var activeConfig: Any?
    @State private var pendingRequest: (token: Int, text: String, source: String, target: String)?

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(macOS 15.0, *) {
            content
                .onChange(of: triggerID) { _, newToken in
                    guard PrivateTranslateCore.canTranslate(text: inputText) else { return }
                    let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let pair = PrivateTranslateCore.resolveLanguages(
                        source: sourceCode,
                        target: targetCode,
                        sample: text
                    )
                    pendingRequest = (token: newToken, text: text, source: pair.source, target: pair.target)
                    onStart()
                    let nextConfig = TranslationSession.Configuration(
                        source: Locale.Language(identifier: pair.source),
                        target: Locale.Language(identifier: pair.target)
                    )
                    if var existing = activeConfig as? TranslationSession.Configuration,
                       existing.source == nextConfig.source,
                       existing.target == nextConfig.target {
                        existing.invalidate()
                        activeConfig = existing
                    } else {
                        activeConfig = nextConfig
                    }
                }
                .translationTask(activeConfig as? TranslationSession.Configuration) { session in
                    guard let request = pendingRequest else { return }
                    // TranslationSession is not Sendable. The system hands it to this closure
                    // alone, and only this one call uses it.
                    nonisolated(unsafe) let session = session
                    do {
                        let response = try await session.translate(request.text)
                        await MainActor.run {
                            guard pendingRequest?.token == request.token else { return }
                            onResult(response.targetText, request.text, request.source, request.target)
                        }
                    } catch {
                        await MainActor.run {
                            guard pendingRequest?.token == request.token else { return }
                            onError(error.localizedDescription)
                        }
                    }
                }
        } else {
            content.onChange(of: triggerID) { _, _ in
                onError("Apple's on-device Translation requires macOS 15 or newer.")
            }
        }
        #else
        content.onChange(of: triggerID) { _, _ in
            onError("Translation framework is unavailable in this build.")
        }
        #endif
    }
}
