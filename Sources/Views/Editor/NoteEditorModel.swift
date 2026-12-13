import UIKit
import Combine

struct ImagePreviewItem: Identifiable {
    let fileName: String
    var id: String { fileName }
}

private final class WeakTextViewBox {
    weak var textView: UITextView?
    init(_ textView: UITextView) {
        self.textView = textView
    }
}

/// 1つの書類の編集状態。ブロック分割・結合・カーソル追跡・フォーカス制御を担当する。
final class NoteEditorModel: ObservableObject {
    let noteId: UUID

    @Published var title: String {
        didSet {
            if title != oldValue { scheduleCommit() }
        }
    }
    @Published private(set) var blocks: [NoteBlock]
    @Published var isEditingText = false
    @Published var showCamera = false
    @Published var showCameraUnavailable = false
    @Published var showSaveError = false
    @Published var isSavingImage = false
    @Published var previewItem: ImagePreviewItem?

    private weak var store: NoteStore?
    private var commitWorkItem: DispatchWorkItem?
    private var textViews: [UUID: WeakTextViewBox] = [:]
    private var didAutoFocus = false

    /// 最後にカーソルがあったテキストブロックと文字位置（UTF-16 オフセット）。
    private(set) var lastFocusedBlockId: UUID?
    private(set) var lastCursorLocation: Int = 0

    /// カメラ起動時点の挿入位置。
    private var pendingInsertion: (blockId: UUID?, location: Int)?

    init(noteId: UUID, store: NoteStore) {
        self.noteId = noteId
        self.store = store
        let note = store.note(noteId)
        _title = Published(initialValue: note?.title ?? "")
        _blocks = Published(initialValue: NoteEditorModel.normalized(note?.blocks ?? []))
    }

    // MARK: - Normalization

    /// 不変条件：テキストブロックは隣接しない／最後は必ずテキストブロック／空にならない。
    static func normalized(_ input: [NoteBlock]) -> [NoteBlock] {
        var result: [NoteBlock] = []
        for block in input {
            if block.kind == .image && (block.imageFileName ?? "").isEmpty {
                continue
            }
            if block.kind == .text, let last = result.last, last.kind == .text {
                let separator = (!last.text.isEmpty && !block.text.isEmpty) ? "\n" : ""
                result[result.count - 1].text = last.text + separator + block.text
            } else {
                result.append(block)
            }
        }
        if result.last?.kind != .text {
            result.append(.text())
        }
        return result
    }

    // MARK: - Text input

    func updateText(blockId: UUID, text: String) {
        guard let index = blocks.firstIndex(where: { $0.id == blockId }),
              blocks[index].text != text else { return }
        blocks[index].text = text
        scheduleCommit()
    }

    func textDidBeginEditing(blockId: UUID, location: Int) {
        lastFocusedBlockId = blockId
        lastCursorLocation = location
        if !isEditingText { isEditingText = true }
    }

    func textDidEndEditing(blockId: UUID) {
        if isEditingText { isEditingText = false }
    }

    func updateCursor(blockId: UUID, location: Int) {
        lastFocusedBlockId = blockId
        lastCursorLocation = location
    }

    // MARK: - Text view registry & focus

    func registerTextView(_ textView: UITextView, for blockId: UUID) {
        textViews[blockId] = WeakTextViewBox(textView)
    }

    func unregisterTextView(_ textView: UITextView, for blockId: UUID) {
        if let box = textViews[blockId], box.textView == nil || box.textView === textView {
            textViews[blockId] = nil
        }
    }

    /// 指定ブロックの指定位置にカーソルを置く。ビュー生成待ちのため数回リトライする。
    func focus(blockId: UUID, location: Int, delay: Double = 0.05, attempts: Int = 10) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self else { return }
            guard self.blocks.contains(where: { $0.id == blockId }) else { return }
            if let textView = self.textViews[blockId]?.textView,
               textView.window != nil,
               textView.becomeFirstResponder() {
                let length = ((textView.text ?? "") as NSString).length
                let clamped = max(0, min(location, length))
                textView.selectedRange = NSRange(location: clamped, length: 0)
                self.updateCursor(blockId: blockId, location: clamped)
                CaretScroller.scrollCaretIntoView(textView)
            } else if attempts > 0 {
                self.focus(blockId: blockId, location: location, delay: 0.1, attempts: attempts - 1)
            }
        }
    }

    /// 空の書類を開いたときは最初からカーソルを出す。
    func autoFocusIfEmpty() {
        guard !didAutoFocus else { return }
        didAutoFocus = true
        if blocks.count == 1, blocks[0].kind == .text, blocks[0].text.isEmpty {
            focus(blockId: blocks[0].id, location: 0, delay: 0.45)
        }
    }

    func focusFirstTextBlock() {
        if let first = blocks.first(where: { $0.kind == .text }) {
            focus(blockId: first.id, location: 0)
        }
    }

    func focusEnd() {
        if let last = blocks.last(where: { $0.kind == .text }) {
            focus(blockId: last.id, location: (last.text as NSString).length)
        }
    }

    func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: - Camera

    func requestCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            showCameraUnavailable = true
            return
        }
        commitNow()
        pendingInsertion = (lastFocusedBlockId, lastCursorLocation)
        endEditing()
        showCamera = true
    }

    func handleCapturedImage(_ image: UIImage) {
        isSavingImage = true
        ImageStorage.shared.saveCapturedImage(image) { [weak self] fileName in
            guard let self = self else { return }
            self.isSavingImage = false
            guard let fileName = fileName else {
                self.pendingInsertion = nil
                self.showSaveError = true
                return
            }
            self.insertImage(fileName: fileName)
        }
    }

    func cameraCancelled() {
        pendingInsertion = nil
    }

    /// 現在のカーソル位置でテキストブロックを前後に分割し、間に画像ブロックを挿入する。
    /// 画像の直下には必ずテキストブロックを置き、そこへカーソルを移す。
    func insertImage(fileName: String) {
        let insertion = pendingInsertion
        pendingInsertion = nil

        var newBlocks = blocks
        let imageBlock = NoteBlock.image(fileName)
        let followingBlock: NoteBlock

        if let targetId = insertion?.blockId,
           let index = newBlocks.firstIndex(where: { $0.id == targetId && $0.kind == .text }) {
            let source = newBlocks[index].text as NSString
            let location = max(0, min(insertion?.location ?? 0, source.length))
            var before = source.substring(to: location)
            var after = source.substring(from: location)
            if before.hasSuffix("\n") { before.removeLast() }
            if after.hasPrefix("\n") { after.removeFirst() }

            newBlocks[index].text = before
            followingBlock = NoteBlock.text(after)
            newBlocks.insert(contentsOf: [imageBlock, followingBlock], at: index + 1)
        } else {
            // カーソル位置が不明な場合は末尾に追加
            followingBlock = NoteBlock.text("")
            newBlocks.append(imageBlock)
            newBlocks.append(followingBlock)
        }

        blocks = NoteEditorModel.normalized(newBlocks)
        lastFocusedBlockId = followingBlock.id
        lastCursorLocation = 0
        commitNow(saveImmediately: true)
        focus(blockId: followingBlock.id, location: 0, delay: 0.35)
    }

    // MARK: - Image blocks

    func openPreview(fileName: String) {
        endEditing()
        previewItem = ImagePreviewItem(fileName: fileName)
    }

    /// 画像ブロックを削除し、前後のテキストブロックを1つに結合する。
    func deleteImageBlock(id: UUID) {
        guard let index = blocks.firstIndex(where: { $0.id == id }),
              blocks[index].kind == .image else { return }
        let fileName = blocks[index].imageFileName

        var newBlocks = blocks
        newBlocks.remove(at: index)

        if index > 0, index < newBlocks.count,
           newBlocks[index - 1].kind == .text, newBlocks[index].kind == .text {
            let previous = newBlocks[index - 1]
            let next = newBlocks[index]
            if lastFocusedBlockId == next.id {
                let separatorLength = (!previous.text.isEmpty && !next.text.isEmpty) ? 1 : 0
                lastFocusedBlockId = previous.id
                lastCursorLocation += (previous.text as NSString).length + separatorLength
            }
        }

        blocks = NoteEditorModel.normalized(newBlocks)
        if previewItem?.fileName == fileName {
            previewItem = nil
        }
        commitNow(saveImmediately: true)
        if let fileName = fileName {
            ImageStorage.shared.deleteImage(fileName: fileName)
        }
    }

    // MARK: - Persistence

    func scheduleCommit() {
        commitWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.commitNow()
        }
        commitWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    func commitNow(saveImmediately: Bool = false) {
        commitWorkItem?.cancel()
        commitWorkItem = nil
        store?.updateNote(id: noteId, title: title, blocks: blocks)
        if saveImmediately {
            store?.saveNow()
        }
    }
}

enum CaretScroller {
    /// 親の UIScrollView（SwiftUI の ScrollView）をスクロールしてキャレットを見える位置に出す。
    static func scrollCaretIntoView(_ textView: UITextView) {
        guard textView.isFirstResponder, let range = textView.selectedTextRange else { return }
        var view: UIView? = textView.superview
        while let current = view, !(current is UIScrollView) {
            view = current.superview
        }
        guard let scrollView = view as? UIScrollView else { return }
        let caret = textView.caretRect(for: range.end)
        guard !caret.isNull, !caret.isInfinite else { return }
        let rect = textView.convert(caret, to: scrollView).insetBy(dx: 0, dy: -32)
        scrollView.scrollRectToVisible(rect, animated: true)
    }
}
