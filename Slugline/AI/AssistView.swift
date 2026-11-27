import SwiftUI

/// The `??` popover: a handful of options, a couple of questions, and a place to ask.
struct AssistView: View {
    @Bindable var assist: AssistController
    @FocusState private var fieldFocused: Bool
    @Environment(\.isStaticPreview) private var isStaticPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
            askField
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { fieldFocused = false }
        .onExitCommand { assist.dismiss() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(assist.contextLabel.uppercased())
                    .font(.system(size: 9.5, weight: .semibold))
                    .kerning(0.8)
                    .foregroundStyle(.tertiary)
                Text(assist.headline)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
            }
            Spacer()
            if !assist.engineName.isEmpty {
                Text(assist.engineName)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch assist.phase {
        case .idle, .loading:
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<4, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(.quaternary)
                        .frame(width: CGFloat([140, 110, 160, 90][i]), height: 12)
                }
            }
            .padding(.vertical, 4)
            .phaseAnimator([0.45, 1.0]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.8) }
        case let .failed(message):
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    SettingsLink { Text("Open Settings…") }
                    Button("Try Again") { assist.run() }
                }
                .controlSize(.small)
            }
        case .ready:
            VStack(alignment: .leading, spacing: 10) {
                if !assist.suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(assist.suggestions.enumerated()), id: \.offset) { index, suggestion in
                            SuggestionRow(index: index, text: suggestion) { assist.choose(suggestion) }
                        }
                    }
                }
                if !assist.sparks.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Spark", systemImage: "sparkle")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(assist.sparks, id: \.self) { spark in
                            Text(spark)
                                .font(.system(size: 12))
                                .italic()
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, assist.suggestions.isEmpty ? 0 : 4)
                }
                if assist.suggestions.isEmpty && assist.sparks.isEmpty {
                    Text("Nothing came to mind. Try asking a question below.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var askField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "questionmark.bubble")
                    .foregroundStyle(.tertiary)
                if isStaticPreview {
                    Text("Ask about this moment…").foregroundStyle(.tertiary)
                    Spacer()
                } else {
                    TextField("Ask about this moment…", text: $assist.question)
                        .textFieldStyle(.plain)
                        .focused($fieldFocused)
                        .onSubmit { assist.ask() }
                }
            }
            .font(.system(size: 12))
            HStack {
                Text("⌘1–⌘5 to choose · esc to close")
                Spacer()
                if !isStaticPreview {
                    Button("Keep “??”") { assist.keepLiteral() }
                        .buttonStyle(.link)
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
        }
    }
}

private struct SuggestionRow: View {
    let index: Int
    let text: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(text)
                    .font(.custom("CourierPrime-Regular", size: 13))
                    .foregroundStyle(.primary)
                Spacer()
                Text("⌘\(index + 1)")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(hovering ? AnyShapeStyle(.selection.opacity(0.35)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
    }
}
