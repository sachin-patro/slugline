import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            WritingSettings()
                .tabItem { Label("Writing", systemImage: "pencil.line") }
            AISettings()
                .tabItem { Label("AI", systemImage: "sparkles") }
            ShortcutsSheet()
                .tabItem { Label("Keys", systemImage: "keyboard") }
        }
        .frame(width: 520)
        .padding(.vertical, 8)
    }
}

private struct WritingSettings: View {
    @AppStorage(Prefs.fontSize) private var fontSize = 14.0
    @AppStorage(Prefs.typewriter) private var typewriter = true
    @AppStorage(Prefs.focusMode) private var focusMode = false
    @AppStorage(Prefs.elementLabels) private var labels = true
    @AppStorage(Prefs.pageBreaks) private var pageBreaks = true
    @AppStorage(AppearancePreference.key) private var appearance = AppearancePreference.system.rawValue
    @AppStorage(Prefs.showWelcome) private var showWelcome = true

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                ForEach(AppearancePreference.allCases) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            Slider(value: $fontSize, in: 11...24, step: 1) {
                Text("Text size")
            } minimumValueLabel: {
                Text("A").font(.system(size: 10))
            } maximumValueLabel: {
                Text("A").font(.system(size: 16))
            }
            Toggle("Typewriter scrolling", isOn: $typewriter)
            Text("Keeps the line you're writing near the middle of the window.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Focus mode", isOn: $focusMode)
            Text("Dims everything but the paragraph you're in.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Show element name in the margin", isOn: $labels)
            Toggle("Show page breaks", isOn: $pageBreaks)
            Toggle("Show the welcome tour when Slugline opens", isOn: $showWelcome)
        }
        .formStyle(.grouped)
        .onChange(of: fontSize) { _, size in NotificationCenter.default.post(name: .sluglinePrefsChanged, object: nil, userInfo: ["fontSize": size]) }
        .onChange(of: typewriter) { NotificationCenter.default.post(name: .sluglinePrefsChanged, object: nil) }
        .onChange(of: focusMode) { NotificationCenter.default.post(name: .sluglinePrefsChanged, object: nil) }
        .onChange(of: labels) { NotificationCenter.default.post(name: .sluglinePrefsChanged, object: nil) }
        .onChange(of: pageBreaks) { NotificationCenter.default.post(name: .sluglinePrefsChanged, object: nil) }
        .onChange(of: appearance) { AppearancePreference.apply() }
    }
}

private struct AISettings: View {
    @AppStorage(Prefs.claudeForSuggestions) private var preferClaude = false
    @State private var key = ""
    @State private var hasKey = Keychain.read() != nil
    @State private var testState: TestState = .idle

    enum TestState: Equatable { case idle, testing, ok, failed(String) }

    var body: some View {
        Form {
            Section {
                LabeledContent("On-device model") {
                    let status = OnDeviceStatus.current
                    HStack(spacing: 6) {
                        Circle().fill(status.isAvailable ? .green : .orange).frame(width: 7, height: 7)
                        Text(status.isAvailable ? "Ready" : "Unavailable")
                    }
                }
                if case let .unavailable(reason) = OnDeviceStatus.current {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                }
                Text("Type ?? anywhere for suggestions. Apple's model runs privately on your Mac, at no cost.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Suggestions (??)")
            }

            Section {
                if hasKey {
                    LabeledContent("API key") {
                        HStack {
                            Text("Saved in Keychain").foregroundStyle(.secondary)
                            Button("Remove", role: .destructive) {
                                Keychain.delete()
                                hasKey = false
                                testState = .idle
                            }
                        }
                    }
                } else {
                    SecureField("API key", text: $key, prompt: Text("sk-ant-…"))
                    HStack {
                        Link("Get a key at console.anthropic.com", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                            .font(.caption)
                        Spacer()
                        Button("Save") {
                            hasKey = Keychain.save(key) && Keychain.read() != nil
                            key = ""
                        }
                        .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if hasKey {
                    HStack {
                        Button("Test Connection") { test() }
                            .disabled(testState == .testing)
                        switch testState {
                        case .idle: EmptyView()
                        case .testing: ProgressView().controlSize(.small)
                        case .ok: Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        case let .failed(message): Text(message).font(.caption).foregroundStyle(.red).lineLimit(3)
                        }
                    }
                }
                Toggle("Use Claude for ?? suggestions too", isOn: $preferClaude)
                    .disabled(!hasKey)
                Text("Claude powers Script Notes — a full read of your draft. Usage is billed to your Anthropic account (a full-length read typically costs well under a dollar). Your script is sent only when you ask.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text("Claude")
            }
        }
        .formStyle(.grouped)
    }

    private func test() {
        guard let client = ClaudeClient.stored else { return }
        testState = .testing
        Task {
            do {
                let schema: [String: Any] = ["type": "object", "properties": ["ok": ["type": "boolean"]],
                                             "required": ["ok"], "additionalProperties": false]
                _ = try await client.structured(system: "Reply with ok: true.", user: "Ping", schema: schema, effort: "low", maxTokens: 2000)
                testState = .ok
            } catch {
                testState = .failed(error.localizedDescription)
            }
        }
    }
}

struct ShortcutsSheet: View {
    private let rows: [(String, String)] = [
        ("Return", "Next element (cue → dialogue → action)"),
        ("Shift-Return", "Line break within an element"),
        ("Tab", "Change element · accept suggestion"),
        ("??", "Suggestions at the caret"),
        ("⌘1 – ⌘7", "Heading, Action, Character, Parenthetical, Dialogue, Transition, Centered"),
        ("⌥⌘A", "New alternative for the selection"),
        ("⌥⌘[  ⌥⌘]", "Previous / next alternative"),
        ("⌘B ⌘I ⌘U", "Bold, italic, underline"),
        ("⇧⌘N", "Script Notes"),
        ("⌥⌘1  ⌥⌘2", "Write · Cards"),
        ("⇧⌘F", "Focus mode"),
    ]

    var body: some View {
        Form {
            ForEach(rows, id: \.0) { key, action in
                LabeledContent {
                    Text(action).foregroundStyle(.secondary)
                } label: {
                    Text(key).font(.system(.body, design: .monospaced))
                }
            }
        }
        .formStyle(.grouped)
    }
}

extension Notification.Name {
    static let sluglinePrefsChanged = Notification.Name("SluglinePrefsChanged")
}
