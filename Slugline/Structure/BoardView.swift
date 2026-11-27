import SluglineKit
import SwiftUI
import UniformTypeIdentifiers

/// Index cards. Drag to reorder scenes in the script; write a one-line synopsis on each card.
struct BoardView: View {
    let editor: EditorController
    @State private var dropTarget: Int?

    private struct Group: Identifiable {
        var id: Int
        var title: String?
        var scenes: [ScriptScene]
    }

    private var groups: [Group] {
        let sections = editor.parsed.sections
        var groups: [Group] = []
        var current = Group(id: -1, title: nil, scenes: [])
        for scene in editor.parsed.scenes {
            if let section = sections.last(where: { $0.lineIndex < scene.lineIndex && $0.depth == 1 }),
               section.lineIndex != current.id {
                if !current.scenes.isEmpty || current.title != nil { groups.append(current) }
                current = Group(id: section.lineIndex, title: section.title, scenes: [])
            }
            current.scenes.append(scene)
        }
        if !current.scenes.isEmpty || current.title != nil { groups.append(current) }
        return groups
    }

    private let columns = [GridItem(.adaptive(minimum: 210, maximum: 280), spacing: 18)]

    var body: some View {
        ScrollView {
            if editor.parsed.scenes.isEmpty {
                ContentUnavailableView("No scenes yet", systemImage: "rectangle.on.rectangle",
                                       description: Text("Every scene heading becomes a card. Start one with “INT.” or “EXT.”"))
                    .padding(.top, 80)
            }
            LazyVStack(alignment: .leading, spacing: 28) {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        if let title = group.title {
                            Text(title)
                                .font(.system(size: 12, weight: .semibold))
                                .textCase(.uppercase)
                                .kerning(0.8)
                                .foregroundStyle(.secondary)
                        }
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                            ForEach(group.scenes) { scene in
                                SceneCard(scene: scene, page: editor.paginated?.page(forLine: scene.lineIndex),
                                          isDropTarget: dropTarget == scene.index,
                                          commitSynopsis: { editor.setSynopsis($0, for: scene) },
                                          open: { editor.jump(to: scene) })
                                    .draggable(SceneDrag(index: scene.index)) {
                                        SceneCard(scene: scene, page: nil, isDropTarget: false, commitSynopsis: { _ in }, open: {})
                                            .frame(width: 220)
                                    }
                                    .dropDestination(for: SceneDrag.self) { items, _ in
                                        guard let from = items.first?.index else { return false }
                                        withAnimation(.snappy) { editor.moveScene(from: from, to: scene.index) }
                                        return true
                                    } isTargeted: { targeted in
                                        dropTarget = targeted ? scene.index : (dropTarget == scene.index ? nil : dropTarget)
                                    }
                            }
                        }
                    }
                }
                if !editor.parsed.scenes.isEmpty {
                    EndDropZone(isTargeted: dropTarget == editor.parsed.scenes.count)
                        .dropDestination(for: SceneDrag.self) { items, _ in
                            guard let from = items.first?.index else { return false }
                            withAnimation(.snappy) { editor.moveScene(from: from, to: editor.parsed.scenes.count) }
                            return true
                        } isTargeted: { targeted in
                            dropTarget = targeted ? editor.parsed.scenes.count : nil
                        }
                }
            }
            .padding(32)
            .padding(.bottom, 40)
        }
    }
}

struct SceneDrag: Codable, Transferable {
    var index: Int
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

struct SceneCard: View {
    let scene: ScriptScene
    let page: Int?
    let isDropTarget: Bool
    let commitSynopsis: (String) -> Void
    let open: () -> Void

    @State private var synopsis = ""
    @FocusState private var editing: Bool
    @Environment(\.isStaticPreview) private var isStaticPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(scene.index + 1)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.tertiary)
                Text(scene.heading)
                    .font(.custom("CourierPrime-Bold", size: 12))
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            if isStaticPreview {
                Text(scene.synopses.first ?? "What changes in this scene?")
                    .font(.system(size: 12))
                    .foregroundStyle(scene.synopses.isEmpty ? .tertiary : .primary)
                    .lineLimit(4)
            } else {
                TextField("What changes in this scene?", text: $synopsis, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .lineLimit(1...4)
                    .focused($editing)
                    .onSubmit { commitSynopsis(synopsis) }
                    .onChange(of: editing) { _, isEditing in
                        if !isEditing, synopsis != (scene.synopses.first ?? "") { commitSynopsis(synopsis) }
                    }
            }
            if scene.synopses.isEmpty, !scene.preview.isEmpty, synopsis.isEmpty {
                Text(scene.preview)
                    .font(.custom("CourierPrime-Italic", size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                ForEach(scene.characters.prefix(4), id: \.self) { name in
                    Text(name)
                        .font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
                if scene.characters.count > 4 {
                    Text("+\(scene.characters.count - 4)").font(.system(size: 9)).foregroundStyle(.tertiary)
                }
                Spacer()
                if let page {
                    Text("p. \(page)").font(.system(size: 9.5).monospacedDigit()).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(14)
        .frame(minHeight: 150, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .textBackgroundColor))
                .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
                .shadow(color: .black.opacity(0.06), radius: 8, y: 4)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isDropTarget ? Color.accentColor : Color.primary.opacity(0.06), lineWidth: isDropTarget ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture(count: 2, perform: open)
        .onAppear { synopsis = scene.synopses.first ?? "" }
        .onChange(of: scene.synopses) { _, new in
            if !editing { synopsis = new.first ?? "" }
        }
        .help("Double-click to open this scene. Drag to reorder.")
    }
}

private struct EndDropZone: View {
    let isTargeted: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.4))
            .frame(height: 54)
            .overlay(Text("Drop here to move a scene to the end").font(.caption).foregroundStyle(.tertiary))
    }
}
