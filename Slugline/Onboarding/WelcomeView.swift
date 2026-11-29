import AppKit
import SwiftUI

/// The welcome tour: one feature per page, a real screenshot, a couple of tips.
struct WelcomeView: View {
    struct Tip: Hashable {
        var keys: [String]
        var text: String
    }

    struct Page: Identifiable, Hashable {
        var id: String { image }
        var image: String
        var eyebrow: String
        var title: String
        var body: String
        var tips: [Tip]
    }

    static let pages: [Page] = [
        Page(image: "OnboardingWelcome", eyebrow: "Welcome to Slugline",
             title: "A friendly and uncluttered space to write screenplays",
             body: "Screenplays have a strict look: where names go, what’s in capitals, how a scene begins. Slugline handles all of it and explains it as you go, so you can spend your time on the story.",
             tips: [
                Tip(keys: [], text: "Your script is plain text (Fountain), so it’s yours to keep and opens in other apps."),
                Tip(keys: ["⇧⌘E"], text: "Export a PDF that looks like a real script, or a Final Draft file."),
             ]),
        Page(image: "OnboardingFormat", eyebrow: "Writing",
             title: "Just type. The page formats itself.",
             body: "A screenplay is built from a few kinds of lines: scene headings, action, character names and dialogue. Return and Tab move you between them, and Slugline remembers your characters and places so you only type them once.",
             tips: [
                Tip(keys: ["int.", "ext."], text: "Start a scene. INT. means inside, EXT. means outside."),
                Tip(keys: ["Tab"], text: "On an empty line, start a character’s name. Press again to try other kinds of line."),
                Tip(keys: ["⏎"], text: "After a name, you’re in dialogue. After dialogue, back to action."),
                Tip(keys: ["Tab", "→"], text: "Accept the grey suggestion."),
             ]),
        Page(image: "OnboardingAssist", eyebrow: "When you’re stuck",
             title: "Stuck on a word? Type ??",
             body: "You’ll see a few words that could fit right where you are, plus a question or two to get you thinking. It suggests words, never lines. The writing stays yours.",
             tips: [
                Tip(keys: ["??"], text: "Right after a word: other ways to say it. After a space: ideas for what comes next."),
                Tip(keys: ["⌘1"], text: "Pick one. Your original is kept, so you can always switch back."),
                Tip(keys: [], text: "Runs locally on your Mac with Apple’s on-device model, so your script stays private."),
             ]),
        Page(image: "OnboardingAlternatives", eyebrow: "Alternatives",
             title: "Keep every version",
             body: "Not sure about a line? Write another version in the same spot and flip between them whenever you like. Nothing gets thrown away.",
             tips: [
                Tip(keys: ["⌥⌘A"], text: "Try another version of the selected word, line or paragraph."),
                Tip(keys: ["⌥⌘[", "⌥⌘]"], text: "Flip between versions, or click the chip in the margin."),
             ]),
        Page(image: "OnboardingCards", eyebrow: "Structure",
             title: "See the whole story",
             body: "Writers often plan a film on index cards, one per scene. Slugline makes a card for every scene you write. Jot down what changes in each one, and drag the cards to reorder your story.",
             tips: [
                Tip(keys: ["⌥⌘2"], text: "Switch to Cards.  ⌥⌘1 to get back to writing."),
                Tip(keys: ["⌃⌘S"], text: "Show the outline of acts and scenes beside the page."),
             ]),
        Page(image: "OnboardingNotes", eyebrow: "Script Notes",
             title: "Fresh eyes on your draft",
             body: "In film, writers share drafts and get back “notes”: what’s working, what isn’t, and why. Script Notes reads your whole draft and does the same, pointing to the exact line and the idea behind each note.",
             tips: [
                Tip(keys: [], text: "It asks questions and explains. It never rewrites your scenes."),
                Tip(keys: ["⇧⌘N"], text: "Open Script Notes. It uses Claude, so add an API key in Settings → AI."),
             ]),
        Page(image: "OnboardingLearn", eyebrow: "Learn as you go",
             title: "Every element, explained",
             body: "Not sure what you’re typing? The margin always names the part of the screenplay you’re in. Click it to see what it’s for, how to write one, and a tip from working writers.",
             tips: [
                Tip(keys: [], text: "New here? Open the tutorial: a two-page scene that teaches the format as you read it."),
             ]),
    ]

    @AppStorage(Prefs.showWelcome) private var showOnStartup = true
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.isStaticPreview) private var isStaticPreview
    @State private var index: Int
    @State private var forward = true

    init(page: Int = 0) {
        _index = State(initialValue: page)
    }

    private var page: Page { Self.pages[index] }
    private var isLast: Bool { index == Self.pages.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                PageContent(page: page)
                    .id(index)
                    .transition(.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            footer
        }
        .frame(width: 780, height: 640)
        .background(.background)
        .onDisappear {
            DispatchQueue.main.async {
                if NSDocumentController.shared.documents.isEmpty { NewDocumentSeed.openNew(with: "") }
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if isStaticPreview {
            HStack {
                Text("☐ Don’t show this again on startup").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Text(isLast ? "Start Writing" : "Next")
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Capsule().fill(Color.accentColor)).foregroundStyle(.white)
            }
            .padding(.horizontal, 28).padding(.vertical, 18).background(.bar)
        } else {
            interactiveFooter
        }
    }

    private var interactiveFooter: some View {
        HStack(spacing: 14) {
            Toggle("Don’t show this again on startup", isOn: Binding(
                get: { !showOnStartup }, set: { showOnStartup = !$0 }))
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            Spacer()

            HStack(spacing: 7) {
                ForEach(Self.pages.indices, id: \.self) { i in
                    Circle()
                        .fill(i == index ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 7, height: 7)
                        .onTapGesture { go(to: i) }
                }
            }

            Spacer()

            if index > 0 {
                Button("Back") { go(to: index - 1) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
            }
            if isLast {
                Button("Open the Tutorial") {
                    dismissWindow(id: "welcome")
                    NewDocumentSeed.openNew(with: NewDocumentSeed.tutorial)
                }
                Button("Start Writing") { dismissWindow(id: "welcome") }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Next") { go(to: index + 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .buttonStyle(.borderedProminent)
                Button("") { go(to: index + 1) }
                    .keyboardShortcut(.defaultAction)
                    .frame(width: 0, height: 0)
                    .opacity(0)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .background(.bar)
    }

    private func go(to i: Int) {
        guard Self.pages.indices.contains(i), i != index else { return }
        forward = i > index
        withAnimation(.smooth(duration: 0.35)) { index = i }
    }
}

private struct PageContent: View {
    let page: WelcomeView.Page

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(page.image)
                .resizable()
                .aspectRatio(720.0 / 380.0, contentMode: .fit)
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
                .frame(maxWidth: .infinity)
                .padding(.top, 30)

            VStack(alignment: .leading, spacing: 10) {
                Text(page.eyebrow.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .kerning(1.2)
                    .foregroundStyle(Color.accentColor)
                Text(page.title)
                    .font(.system(size: 24, weight: .semibold, design: .serif))
                Text(page.body)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(page.tips, id: \.self) { tip in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if tip.keys.isEmpty {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.tertiary)
                                    .frame(minWidth: 18)
                            } else {
                                HStack(spacing: 4) {
                                    ForEach(tip.keys, id: \.self) { KeyCap($0) }
                                }
                            }
                            Text(tip.text)
                                .font(.system(size: 12.5))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 48)
            .padding(.top, 26)
            Spacer(minLength: 0)
        }
    }
}

private struct KeyCap: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium, design: label.allSatisfy(\.isLetter) ? .default : .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.14)))
    }
}
