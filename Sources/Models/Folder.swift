import Foundation

/// 無制限に入れ子にできるフォルダ。ルート直下は parentId == nil。
struct Folder: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var parentId: UUID?
    var createdAt: Date

    init(id: UUID = UUID(), name: String, parentId: UUID?, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.parentId = parentId
        self.createdAt = createdAt
    }
}

/// フォルダツリーを平坦化した1行分（移動先ピッカーで使用）。
struct FolderTreeEntry: Identifiable {
    let folder: Folder
    let depth: Int
    var id: UUID { folder.id }
}
