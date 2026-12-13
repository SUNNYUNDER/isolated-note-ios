import Foundation
import Combine

/// フォルダ・書類のメタデータを保持し、notes_data.json へ永続化する。
final class NoteStore: ObservableObject {
    @Published private(set) var folders: [Folder] = []
    @Published private(set) var notes: [Note] = []

    private var saveWorkItem: DispatchWorkItem?

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    init() {
        FileLocations.prepareDirectories()
        let loaded = load()
        // 読み込みに失敗した場合は参照集合が空になり全画像が消えるので掃除しない
        if loaded {
            ImageStorage.shared.removeOrphanFiles(referencedFileNames: referencedImageFileNames())
        }
    }

    // MARK: - Load / Save

    private func load() -> Bool {
        let url = FileLocations.dataFile
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        do {
            let data = try Data(contentsOf: url)
            let appData = try decoder.decode(AppData.self, from: data)
            folders = appData.folders
            notes = appData.notes
            return true
        } catch {
            // 壊れたファイルは上書きで失わないよう退避しておく
            let backup = FileLocations.documents
                .appendingPathComponent("notes_data.corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: url, to: backup)
            FileLocations.excludeFromBackup(backup)
            return false
        }
    }

    /// 入力中など頻繁な変更向けのデバウンス保存。
    func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    func saveNow() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        let snapshot = AppData(folders: folders, notes: notes)
        guard let data = try? encoder.encode(snapshot) else { return }
        let url = FileLocations.dataFile
        do {
            try data.write(to: url, options: .atomic)
            FileLocations.excludeFromBackup(url)
        } catch {
            print("IsoNote: failed to save data: \(error)")
        }
    }

    func referencedImageFileNames() -> Set<String> {
        Set(notes.flatMap { $0.imageFileNames })
    }

    // MARK: - Queries

    func folder(_ id: UUID) -> Folder? {
        folders.first { $0.id == id }
    }

    func note(_ id: UUID) -> Note? {
        notes.first { $0.id == id }
    }

    func subfolders(of parentId: UUID?) -> [Folder] {
        folders
            .filter { $0.parentId == parentId }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func sortedNotes(in folderId: UUID?) -> [Note] {
        notes
            .filter { $0.folderId == folderId }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// 指定フォルダ自身とすべての子孫フォルダの ID。
    func descendantFolderIds(of id: UUID) -> Set<UUID> {
        var result: Set<UUID> = [id]
        var queue: [UUID] = [id]
        while let current = queue.popLast() {
            for child in folders where child.parentId == current && !result.contains(child.id) {
                result.insert(child.id)
                queue.append(child.id)
            }
        }
        return result
    }

    /// 自分自身・子孫への移動を禁止（循環防止）。
    func canMoveFolder(_ id: UUID, to target: UUID?) -> Bool {
        guard let target = target else { return true }
        return !descendantFolderIds(of: id).contains(target)
    }

    /// 配下（再帰）のフォルダ数・書類数。
    func contentCount(of folderId: UUID) -> (folders: Int, notes: Int) {
        let ids = descendantFolderIds(of: folderId)
        let noteCount = notes.filter { note in
            guard let fid = note.folderId else { return false }
            return ids.contains(fid)
        }.count
        return (ids.count - 1, noteCount)
    }

    func directItemCount(of folderId: UUID) -> Int {
        folders.filter { $0.parentId == folderId }.count + notes.filter { $0.folderId == folderId }.count
    }

    func flattenedFolderTree() -> [FolderTreeEntry] {
        var result: [FolderTreeEntry] = []
        func walk(_ parent: UUID?, depth: Int) {
            for folder in subfolders(of: parent) {
                result.append(FolderTreeEntry(folder: folder, depth: depth))
                walk(folder.id, depth: depth + 1)
            }
        }
        walk(nil, depth: 1)
        return result
    }

    // MARK: - Folder mutations

    @discardableResult
    func createFolder(name: String, parentId: UUID?) -> Folder {
        let folder = Folder(name: Self.cleanName(name, fallback: "新規フォルダ"), parentId: parentId)
        folders.append(folder)
        saveNow()
        return folder
    }

    func renameFolder(_ id: UUID, to name: String) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = Self.cleanName(name, fallback: folders[index].name)
        saveNow()
    }

    func moveFolder(_ id: UUID, to target: UUID?) {
        guard canMoveFolder(id, to: target),
              let index = folders.firstIndex(where: { $0.id == id }) else { return }
        if let target = target, folder(target) == nil { return }
        folders[index].parentId = target
        saveNow()
    }

    /// サブフォルダ・書類・画像・サムネイルを再帰的にすべて削除する。
    func deleteFolder(_ id: UUID) {
        let ids = descendantFolderIds(of: id)
        let doomedNotes = notes.filter { note in
            guard let fid = note.folderId else { return false }
            return ids.contains(fid)
        }
        ImageStorage.shared.deleteImages(doomedNotes.flatMap { $0.imageFileNames })
        let doomedNoteIds = Set(doomedNotes.map { $0.id })
        notes.removeAll { doomedNoteIds.contains($0.id) }
        folders.removeAll { ids.contains($0.id) }
        saveNow()
    }

    // MARK: - Note mutations

    @discardableResult
    func createNote(in folderId: UUID?) -> Note {
        let note = Note(folderId: folderId)
        notes.append(note)
        saveNow()
        return note
    }

    func renameNote(_ id: UUID, to title: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        notes[index].updatedAt = Date()
        saveNow()
    }

    func moveNote(_ id: UUID, to folderId: UUID?) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        if let folderId = folderId, folder(folderId) == nil { return }
        notes[index].folderId = folderId
        saveNow()
    }

    func deleteNote(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        ImageStorage.shared.deleteImages(notes[index].imageFileNames)
        notes.remove(at: index)
        saveNow()
    }

    /// エディタからの内容反映（デバウンス保存）。
    func updateNote(id: UUID, title: String, blocks: [NoteBlock]) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        if notes[index].title == title && notes[index].blocks == blocks { return }
        notes[index].title = title
        notes[index].blocks = blocks
        notes[index].updatedAt = Date()
        scheduleSave()
    }

    private static func cleanName(_ name: String, fallback: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}
