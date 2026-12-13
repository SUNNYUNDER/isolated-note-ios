import SwiftUI

/// フォルダ／書類の移動先を選ぶシート。自身・子孫フォルダは選択不可。
struct MoveDestinationPicker: View {
    let item: ItemRef

    @EnvironmentObject private var store: NoteStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                destinationRow(target: nil, name: "ルート（最上位）", depth: 0, icon: "house.fill")
                ForEach(store.flattenedFolderTree()) { entry in
                    destinationRow(target: entry.folder.id, name: entry.folder.name, depth: entry.depth, icon: "folder.fill")
                }
            }
            .listStyle(.plain)
            .navigationTitle("移動先を選択")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
            }
        }
    }

    private var currentLocation: UUID? {
        switch item {
        case .folder(let id):
            return store.folder(id)?.parentId
        case .note(let id):
            return store.note(id)?.folderId
        }
    }

    private func isForbidden(_ target: UUID?) -> Bool {
        switch item {
        case .folder(let id):
            return !store.canMoveFolder(id, to: target)
        case .note:
            return false
        }
    }

    @ViewBuilder
    private func destinationRow(target: UUID?, name: String, depth: Int, icon: String) -> some View {
        let isCurrent = (target == currentLocation)
        let forbidden = isForbidden(target)
        Button {
            move(to: target)
        } label: {
            HStack(spacing: 8) {
                Color.clear.frame(width: CGFloat(depth) * 16, height: 1)
                Image(systemName: icon)
                    .foregroundStyle(forbidden ? Color.secondary : Color.yellow)
                Text(name)
                    .foregroundStyle(forbidden || isCurrent ? Color.secondary : Color.primary)
                    .lineLimit(1)
                Spacer()
                if isCurrent {
                    Text("現在の場所")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if forbidden {
                    Text("移動不可")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(isCurrent || forbidden)
    }

    private func move(to target: UUID?) {
        switch item {
        case .folder(let id):
            store.moveFolder(id, to: target)
        case .note(let id):
            store.moveNote(id, to: target)
        }
        dismiss()
    }
}
