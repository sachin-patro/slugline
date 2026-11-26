import SluglineKit
import SwiftUI

/// The sidebar: acts, scenes and cast at a glance. Click to jump.
struct OutlineView: View {
    let editor: EditorController

    private enum Item: Identifiable {
        case section(ScriptSection)
        case scene(ScriptScene)
        var id: String {
            switch self {
            case let .section(s): "section-\(s.lineIndex)"
            case let .scene(s): "scene-\(s.lineIndex)"
            }
        }
        var line: Int {
            switch self {
            case let .section(s): s.lineIndex
            case let .scene(s): s.lineIndex
            }
        }
    }

    private var items: [Item] {
        (editor.parsed.sections.map(Item.section) + editor.parsed.scenes.map(Item.scene)).sorted { $0.line < $1.line }
    }

    var body: some View {
        let currentScene = editor.currentScene?.lineIndex
        List {
            if items.isEmpty {
                Text("Scenes appear here as you write headings like “INT. KITCHEN - NIGHT”.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            }
            ForEach(items) { item in
                switch item {
                case let .section(section):
                    Text(section.title)
                        .font(.system(size: section.depth == 1 ? 12 : 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .kerning(0.6)
                        .padding(.top, 10)
                        .padding(.leading, CGFloat(section.depth - 1) * 10)
                        .contentShape(Rectangle())
                        .onTapGesture { editor.jump(toLine: section.lineIndex) }
                case let .scene(scene):
                    SceneRow(scene: scene, isCurrent: scene.lineIndex == currentScene,
                             page: editor.paginated?.page(forLine: scene.lineIndex))
                        .contentShape(Rectangle())
                        .onTapGesture { editor.jump(to: scene) }
                }
            }
            if !editor.parsed.characters.isEmpty {
                SwiftUI.Section("Characters") {
                    ForEach(editor.parsed.characters, id: \.self) { name in
                        Text(name)
                            .font(.custom("CourierPrime-Regular", size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 10)
            }
        }
        .listStyle(.sidebar)
    }
}

private struct SceneRow: View {
    let scene: ScriptScene
    let isCurrent: Bool
    let page: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(scene.index + 1)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 18, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(scene.heading)
                    .font(.custom(isCurrent ? "CourierPrime-Bold" : "CourierPrime-Regular", size: 11.5))
                    .lineLimit(2)
                if let synopsis = scene.synopses.first {
                    Text(synopsis)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if let page {
                Text("\(page)")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(isCurrent ? Color.accentColor.opacity(0.12).clipShape(RoundedRectangle(cornerRadius: 6)) : nil)
    }
}
