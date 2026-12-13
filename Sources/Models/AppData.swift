import Foundation

/// notes_data.json に保存されるルートオブジェクト。
struct AppData: Codable {
    var version: Int = 1
    var folders: [Folder] = []
    var notes: [Note] = []
}
