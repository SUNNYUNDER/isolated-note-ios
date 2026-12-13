import UIKit

/// 撮影画像とサムネイルをアプリ専用領域にのみ保存する（写真アプリには一切保存しない）。
final class ImageStorage {
    static let shared = ImageStorage()

    static let thumbnailMaxPixel: CGFloat = 1000

    private let cache = NSCache<NSString, UIImage>()
    private let ioQueue = DispatchQueue(label: "IsoNote.ImageStorage", qos: .userInitiated)

    private init() {
        cache.countLimit = 120
    }

    func imageURL(for fileName: String) -> URL {
        FileLocations.imagesDirectory.appendingPathComponent(fileName)
    }

    func thumbnailURL(for fileName: String) -> URL {
        FileLocations.thumbnailsDirectory.appendingPathComponent(fileName)
    }

    // MARK: - Save

    /// 画像を JPEG で Documents/IsolatedImages/ に直書きし、Documents/Thumbnails/ にサムネイルを生成する。
    /// 完了はメインスレッドで通知（失敗時は nil）。
    func saveCapturedImage(_ image: UIImage, completion: @escaping (String?) -> Void) {
        ioQueue.async { [weak self] in
            guard let self = self else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let fileName = UUID().uuidString + ".jpg"
            let ok = self.writeFiles(for: image, fileName: fileName)
            DispatchQueue.main.async { completion(ok ? fileName : nil) }
        }
    }

    private func writeFiles(for image: UIImage, fileName: String) -> Bool {
        FileLocations.prepareDirectories()

        let full = Self.render(image, maxPixel: nil)
        let thumb = Self.render(full, maxPixel: Self.thumbnailMaxPixel)

        guard let fullData = full.jpegData(compressionQuality: 0.85),
              let thumbData = thumb.jpegData(compressionQuality: 0.75) else {
            return false
        }

        let fullURL = imageURL(for: fileName)
        let thumbURL = thumbnailURL(for: fileName)
        do {
            try fullData.write(to: fullURL, options: .atomic)
            try thumbData.write(to: thumbURL, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: fullURL)
            try? FileManager.default.removeItem(at: thumbURL)
            return false
        }
        FileLocations.excludeFromBackup(fullURL)
        FileLocations.excludeFromBackup(thumbURL)
        cache.setObject(thumb, forKey: fileName as NSString)
        return true
    }

    /// 向きを正規化しつつ、必要なら長辺 maxPixel に縮小して再描画する。
    static func render(_ image: UIImage, maxPixel: CGFloat?) -> UIImage {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        guard pixelWidth > 0, pixelHeight > 0 else { return image }

        var target = CGSize(width: pixelWidth, height: pixelHeight)
        if let maxPixel = maxPixel {
            let longSide = max(pixelWidth, pixelHeight)
            if longSide > maxPixel {
                let ratio = maxPixel / longSide
                target = CGSize(width: (pixelWidth * ratio).rounded(), height: (pixelHeight * ratio).rounded())
            }
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    // MARK: - Load

    func thumbnail(for fileName: String) -> UIImage? {
        guard !fileName.isEmpty else { return nil }
        let key = fileName as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        if let image = UIImage(contentsOfFile: thumbnailURL(for: fileName).path) {
            cache.setObject(image, forKey: key)
            return image
        }
        // サムネイルが欠けている場合はフル画像から再生成
        guard let full = UIImage(contentsOfFile: imageURL(for: fileName).path) else { return nil }
        let thumb = Self.render(full, maxPixel: Self.thumbnailMaxPixel)
        if let data = thumb.jpegData(compressionQuality: 0.75) {
            let url = thumbnailURL(for: fileName)
            if (try? data.write(to: url, options: .atomic)) != nil {
                FileLocations.excludeFromBackup(url)
            }
        }
        cache.setObject(thumb, forKey: key)
        return thumb
    }

    func fullImage(for fileName: String) -> UIImage? {
        guard !fileName.isEmpty else { return nil }
        return UIImage(contentsOfFile: imageURL(for: fileName).path)
    }

    // MARK: - Delete

    func deleteImage(fileName: String) {
        deleteImages([fileName])
    }

    func deleteImages(_ fileNames: [String]) {
        let names = fileNames.filter { !$0.isEmpty }
        guard !names.isEmpty else { return }
        for name in names {
            cache.removeObject(forKey: name as NSString)
        }
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let fm = FileManager.default
            for name in names {
                try? fm.removeItem(at: self.imageURL(for: name))
                try? fm.removeItem(at: self.thumbnailURL(for: name))
            }
        }
    }

    /// どの書類からも参照されていない画像・サムネイルを削除する（孤児ファイル掃除）。
    func removeOrphanFiles(referencedFileNames: Set<String>) {
        ioQueue.async {
            let fm = FileManager.default
            for dir in [FileLocations.imagesDirectory, FileLocations.thumbnailsDirectory] {
                guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
                for url in urls where !referencedFileNames.contains(url.lastPathComponent) {
                    try? fm.removeItem(at: url)
                }
            }
        }
    }
}
