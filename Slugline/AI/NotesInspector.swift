import SwiftUI

/// Script Notes from Claude, in the inspector. Teacher's margin notes — never rewrites.
struct NotesInspector: View {
    let editor: EditorController
    @Bindable var coach: CoachController
    @Environment(\.isStaticPreview) private var isStaticPreview

    var body: some View {
        if isStaticPreview {
            content
        } else {
            ScrollView { content }
                .scrollContentBackground(.hidden)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            switch coach.phase {
            case .idle:
                intro
            case let .reading(count):
                reading(count)
            case let .failed(message):
                failure(message)
                if coach.notes != nil { notesList }
            case .ready:
                notesList
            }
        }
        .padding(18)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Script Notes")
                .font(.system(size: 15, weight: .semibold))
            Text("A read of your whole draft. It explains what it notices and asks questions — the writing stays yours.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !coach.hasKey {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Needs a Claude API key", systemImage: "key")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Script Notes uses Claude to read long scripts closely. Add your key in Settings; it's stored in your Keychain.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    SettingsLink { Text("Open Settings…") }
                        .controlSize(.small)
                }
                .padding(12)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            }
            focusField
            Button {
                coach.run()
            } label: {
                Label("Read My Script", systemImage: "book")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .disabled(!coach.hasKey)
        }
    }

    private var focusField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Anything you're unsure about?")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("e.g. Is the middle too slow?", text: $coach.focus, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func reading(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(count == 0 ? "Reading your script…" : "Writing notes…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Text("A close read takes a minute or two for a full-length draft.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Button("Cancel") { coach.cancel() }
                .controlSize(.small)
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Try Again") { coach.run() }
                SettingsLink { Text("Settings…") }
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private var notesList: some View {
        if let notes = coach.notes {
            VStack(alignment: .leading, spacing: 14) {
                Text(notes.overview)
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
                if !notes.strengths.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Working", systemImage: "checkmark.seal")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.green)
                        ForEach(notes.strengths, id: \.self) { s in
                            Text("· " + s)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                ForEach(notes.notes) { note in
                    NoteCard(note: note) { editor.reveal(quote: note.quote) }
                }
                if !isStaticPreview {
                Divider().padding(.vertical, 4)
                focusField
                Button {
                    coach.run()
                } label: {
                    Label("Read Again", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                if let readAt = coach.readAt {
                    Text("Read \(readAt.formatted(.relative(presentation: .named)))")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                }
            }
        }
    }
}

private struct NoteCard: View {
    let note: CoachController.Note
    let reveal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(note.category.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .kerning(0.8)
                    .foregroundStyle(color)
                Spacer()
            }
            Text(note.title)
                .font(.system(size: 13, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            if !note.quote.isEmpty {
                Button(action: reveal) {
                    Text(note.quote)
                        .font(.custom("CourierPrime-Regular", size: 11.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .padding(.leading, 8)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(color.opacity(0.6)).frame(width: 2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
                .help("Show in script")
            }
            Text(note.observation)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Text(note.question)
                .font(.system(size: 12))
                .italic()
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Label {
                Text(note.principle).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "lightbulb")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var color: Color {
        switch note.category {
        case "structure": .indigo
        case "character": .orange
        case "dialogue": .teal
        case "pacing": .pink
        case "visual": .purple
        case "format": .gray
        default: .blue
        }
    }
}
