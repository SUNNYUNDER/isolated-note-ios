import Foundation

/// アプリ専用領域内のファイルパスを一元管理する。
enum FileLocations {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var dataFile: URL {
        documents.appendingPathComponent("notes_data.json")
    }

    static var imagesDirectory: URL {
        documents.appendingPathComponent("IsolatedImages", isDirectory: true)
    }

    static var thumbnailsDirectory: URL {
        documents.appendingPathComponent("Thumbnails", isDirectory: true)
    }

    static func prepareDirectories() {
        let fm = FileManager.default
        for dir in [imagesDirectory, thumbnailsDirectory] {
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            excludeFromBackup(dir)
        }
    }

    /// iCloud バックアップ対象外にする。atomic 書き込みでファイルが置き換わると
    /// 属性が消えるため、書き込みのたびに呼び出す。
    static func excludeFromBackup(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }
}
