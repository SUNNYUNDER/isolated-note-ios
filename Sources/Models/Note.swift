import Foundation

enum BlockKind: String, Codable {
    case text
    case image
}

/// 書類を構成するブロック（テキスト or 画像）。
struct NoteBlock: Identifiable, Codable, Hashable {
    var id: UUID
    var kind: BlockKind
    var text: String
    var imageFileName: String?

    init(id: UUID = UUID(), kind: BlockKind, text: String = "", imageFileName: String? = nil) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imageFileName = imageFileName
    }

    static func text(_ value: String = "") -> NoteBlock {
        NoteBlock(kind: .text, text: value)
    }

    static func image(_ fileName: String) -> NoteBlock {
        NoteBlock(kind: .image, imageFileName: fileName)
    }
}

/// 書類（ノート）。folderId == nil はルート直下。
struct Note: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var folderId: UUID?
    var blocks: [NoteBlock]
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(),
         title: String = "",
         folderId: UUID?,
         blocks: [NoteBlock] = [.text()],
         createdAt: Date = Date(),
         updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.folderId = folderId
        self.blocks = blocks
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var imageFileNames: [String] {
        blocks.compactMap { $0.kind == .image ? $0.imageFileName : nil }
    }

    var firstImageFileName: String? {
        imageFileNames.first
    }

    private var firstTextLine: String? {
        for block in blocks where block.kind == .text {
            for line in block.text.split(separator: "\n", omittingEmptySubsequences: true) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let line = firstTextLine { return line }
        return "無題の書類"
    }

    var previewText: String {
        let joined = blocks
            .filter { $0.kind == .text }
            .map { $0.text }
            .joined(separator: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if joined.isEmpty {
            return imageFileNames.isEmpty ? "テキストなし" : "画像 \(imageFileNames.count) 枚"
        }
        return String(joined.prefix(80))
    }
}
