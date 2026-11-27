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
        Page(image: "OnboardingWelcome", eyebrow: "Welcome",
             title: "A quiet place to write your screenplay",
             body: "Slugline lays out every page the way Hollywood expects — so you can stop thinking about margins and start thinking about your story.",
             tips: [
                Tip(keys: [], text: "Scripts are plain Fountain text: yours to keep, open anywhere."),
                Tip(keys: ["⇧⌘E"], text: "Export a properly formatted PDF or a Final Draft file anytime."),
             ]),
        Page(image: "OnboardingFormat", eyebrow: "Writing",
             title: "The page formats itself",
             body: "Just type. Return and Tab move you between the parts of a screenplay, and Slugline remembers your characters and places.",
             tips: [
                Tip(keys: ["int.", "ext."], text: "Start a line with these to begin a scene."),
                Tip(keys: ["Tab"], text: "On an empty line, start a character’s name. Again to cycle elements."),
                Tip(keys: ["⏎"], text: "After a name, jump to dialogue. After dialogue, back to action."),
                Tip(keys: ["Tab", "→"], text: "Accept the grey suggestion for a name or place."),
             ]),
        Page(image: "OnboardingAssist", eyebrow: "Help, not ghostwriting",
             title: "Stuck on a word? Type ??",
             body: "You’ll get a few options for exactly the spot you’re on, and a question or two to think about. It never writes your script.",
             tips: [
                Tip(keys: ["??"], text: "Right after a word: other ways to say it. After a space: what could come next."),
                Tip(keys: ["⌘1"], text: "Pick an option — your original is kept as an alternative."),
                Tip(keys: [], text: "Runs privately on your Mac with Apple Intelligence."),
             ]),
        Page(image: "OnboardingAlternatives", eyebrow: "Alternatives",
             title: "Keep every version",
             body: "Not sure about a line? Write another one in the same spot. Flip between them any time — nothing is ever overwritten.",
             tips: [
                Tip(keys: ["⌥⌘A"], text: "Make an alternative of the selected word, line or paragraph."),
                Tip(keys: ["⌥⌘[", "⌥⌘]"], text: "Flip between versions, or click the chip in the margin."),
             ]),
        Page(image: "OnboardingCards", eyebrow: "Structure",
             title: "See the whole story",
             body: "Every scene becomes an index card. Write what changes in each one, and drag cards to rearrange the script.",
             tips: [
                Tip(keys: ["⌥⌘2"], text: "Switch to Cards.  ⌥⌘1 to get back to writing."),
                Tip(keys: ["⌃⌘S"], text: "Show the outline of acts and scenes beside the page."),
             ]),
        Page(image: "OnboardingNotes", eyebrow: "Script Notes",
             title: "Notes from a teacher",
             body: "When a draft is ready, Claude reads the whole thing: what’s working, what isn’t, and the craft idea behind each note — pointing to the exact line.",
             tips: [
                Tip(keys: ["⇧⌘N"], text: "Open Script Notes. Needs a Claude API key in Settings → AI."),
                Tip(keys: [], text: "It explains and asks questions. The writing stays yours."),
             ]),
        Page(image: "OnboardingLearn", eyebrow: "Learn as you go",
             title: "Every element, explained",
             body: "The margin always names the part of the screenplay you’re in. Click it to learn what it is, how to type it, and a tip from the craft.",
             tips: [
                Tip(keys: [], text: "New to screenplays? The tutorial script is a two-page tour written as a scene."),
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
