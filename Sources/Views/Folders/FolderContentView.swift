import SwiftUI

/// 一覧上の操作対象（フォルダ or 書類）。
enum ItemRef: Identifiable, Hashable {
    case folder(UUID)
    case note(UUID)

    var id: String {
        switch self {
        case .folder(let id): return "folder-" + id.uuidString
        case .note(let id): return "note-" + id.uuidString
        }
    }
}

/// 1つのフォルダ（またはルート）の中身：子フォルダ一覧＋書類一覧。
struct FolderContentView: View {
    let folderId: UUID?

    @EnvironmentObject private var store: NoteStore
    @EnvironmentObject private var router: Router

    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""

    @State private var renameTarget: ItemRef?
    @State private var renameText = ""
    @State private var showRenameAlert = false

    @State private var moveTarget: ItemRef?

    @State private var deleteTarget: ItemRef?
    @State private var showDeleteConfirm = false

    private var title: String {
        guard let folderId = folderId else { return "ノート" }
        return store.folder(folderId)?.name ?? "フォルダ"
    }

    var body: some View {
        let subfolders = store.subfolders(of: folderId)
        let notes = store.sortedNotes(in: folderId)

        List {
            if subfolders.isEmpty && notes.isEmpty {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "tray")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("まだ何もありません")
                            .font(.headline)
                        Text("下のボタンから「新規フォルダ」または「新規書類」を作成できます。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
            }

            if !subfolders.isEmpty {
                Section("フォルダ") {
                    ForEach(subfolders) { folder in
                        NavigationLink(value: Route.folder(folder.id)) {
                            FolderRow(name: folder.name, count: store.directItemCount(of: folder.id))
                        }
                        .contextMenu { contextMenuItems(for: .folder(folder.id)) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            swipeButtons(for: .folder(folder.id))
                        }
                    }
                }
            }

            if !notes.isEmpty {
                Section("書類") {
                    ForEach(notes) { note in
                        NavigationLink(value: Route.note(note.id)) {
                            NoteRow(note: note)
                        }
                        .contextMenu { contextMenuItems(for: .note(note.id)) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            swipeButtons(for: .note(note.id))
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    newFolderName = ""
                    showNewFolderAlert = true
                } label: {
                    Label("新規フォルダ", systemImage: "folder.badge.plus")
                        .labelStyle(.titleAndIcon)
                }
                Spacer()
                Button {
                    let note = store.createNote(in: folderId)
                    router.path.append(Route.note(note.id))
                } label: {
                    Label("新規書類", systemImage: "square.and.pencil")
                        .labelStyle(.titleAndIcon)
                }
            }
        }
        .alert("新規フォルダ", isPresented: $showNewFolderAlert) {
            TextField("フォルダ名", text: $newFolderName)
            Button("作成") {
                store.createFolder(name: newFolderName, parentId: folderId)
            }
            Button("キャンセル", role: .cancel) {}
        }
        .alert("名前を変更", isPresented: $showRenameAlert) {
            TextField("名前", text: $renameText)
            Button("保存") { applyRename() }
            Button("キャンセル", role: .cancel) { renameTarget = nil }
        }
        .confirmationDialog("削除しますか？",
                            isPresented: $showDeleteConfirm,
                            titleVisibility: .visible,
                            presenting: deleteTarget) { target in
            Button("削除", role: .destructive) { performDelete(target) }
            Button("キャンセル", role: .cancel) { deleteTarget = nil }
        } message: { target in
            Text(deleteMessage(for: target))
        }
        .sheet(item: $moveTarget) { target in
            MoveDestinationPicker(item: target)
                .environmentObject(store)
        }
    }

    // MARK: - Row actions

    @ViewBuilder
    private func contextMenuItems(for item: ItemRef) -> some View {
        Button {
            beginRename(item)
        } label: {
            Label("名前を変更", systemImage: "pencil")
        }
        Button {
            moveTarget = item
        } label: {
            Label("移動", systemImage: "folder")
        }
        Button(role: .destructive) {
            beginDelete(item)
        } label: {
            Label("削除", systemImage: "trash")
        }
    }

    @ViewBuilder
    private func swipeButtons(for item: ItemRef) -> some View {
        Button(role: .destructive) {
            beginDelete(item)
        } label: {
            Label("削除", systemImage: "trash")
        }
        Button {
            moveTarget = item
        } label: {
            Label("移動", systemImage: "folder")
        }
        .tint(.indigo)
        Button {
            beginRename(item)
        } label: {
            Label("名前変更", systemImage: "pencil")
        }
        .tint(.orange)
    }

    private func beginRename(_ item: ItemRef) {
        switch item {
        case .folder(let id):
            renameText = store.folder(id)?.name ?? ""
        case .note(let id):
            renameText = store.note(id)?.title ?? ""
        }
        renameTarget = item
        showRenameAlert = true
    }

    private func applyRename() {
        guard let target = renameTarget else { return }
        switch target {
        case .folder(let id):
            store.renameFolder(id, to: renameText)
        case .note(let id):
            store.renameNote(id, to: renameText)
        }
        renameTarget = nil
    }

    private func beginDelete(_ item: ItemRef) {
        deleteTarget = item
        showDeleteConfirm = true
    }

    private func performDelete(_ item: ItemRef) {
        switch item {
        case .folder(let id):
            store.deleteFolder(id)
        case .note(let id):
            store.deleteNote(id)
        }
        deleteTarget = nil
    }

    private func deleteMessage(for item: ItemRef) -> String {
        switch item {
        case .folder(let id):
            let name = store.folder(id)?.name ?? "フォルダ"
            let count = store.contentCount(of: id)
            if count.folders == 0 && count.notes == 0 {
                return "「\(name)」を削除します。"
            }
            return "「\(name)」と、その中のフォルダ \(count.folders) 個・書類 \(count.notes) 件（画像を含む）をすべて削除します。この操作は取り消せません。"
        case .note(let id):
            let name = store.note(id)?.displayTitle ?? "書類"
            return "「\(name)」と、その中の画像をすべて削除します。この操作は取り消せません。"
        }
    }
}

// MARK: - Rows

struct FolderRow: View {
    let name: String
    let count: Int

    var body: some View {
        HStack {
            Image(systemName: "folder.fill")
                .foregroundStyle(.yellow)
            Text(name)
                .lineLimit(1)
            Spacer()
            Text("\(count)")
                .foregroundStyle(.secondary)
                .font(.subheadline)
        }
    }
}

struct NoteRow: View {
    let note: Note

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(note.displayTitle)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(Self.dateFormatter.string(from: note.updatedAt))
                    Text(note.previewText)
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let fileName = note.firstImageFileName,
               let thumb = ImageStorage.shared.thumbnail(for: fileName) {
                Image(uiImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.vertical, 2)
    }
}
