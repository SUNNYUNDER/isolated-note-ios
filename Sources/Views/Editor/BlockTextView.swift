import SwiftUI
import UIKit

/// プレースホルダー付き・スクロール無効（高さ自動伸縮）の UITextView。
final class GrowingTextView: UITextView {
    let placeholderLabel = UILabel()

    var placeholder: String? {
        didSet {
            placeholderLabel.text = placeholder
            updatePlaceholderVisibility()
        }
    }

    override var text: String! {
        didSet { updatePlaceholderVisibility() }
    }

    override var font: UIFont? {
        didSet { placeholderLabel.font = font }
    }

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        placeholderLabel.textColor = .placeholderText
        placeholderLabel.numberOfLines = 1
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.isUserInteractionEnabled = false
        addSubview(placeholderLabel)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        placeholderLabel.textColor = .placeholderText
        addSubview(placeholderLabel)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let x = textContainerInset.left + textContainer.lineFragmentPadding
        let lineHeight = (font ?? UIFont.preferredFont(forTextStyle: .body)).lineHeight
        placeholderLabel.frame = CGRect(x: x,
                                        y: textContainerInset.top,
                                        width: max(0, bounds.width - x - textContainerInset.right),
                                        height: ceil(lineHeight))
    }

    func updatePlaceholderVisibility() {
        placeholderLabel.isHidden = (placeholder == nil) || !(text ?? "").isEmpty
    }
}

/// テキストブロック1つ分。カーソル位置をモデルへ通知し、キーボード上にカメラボタンを出す。
struct BlockTextView: UIViewRepresentable {
    let blockId: UUID
    let text: String
    let placeholder: String?
    let model: NoteEditorModel

    func makeCoordinator() -> Coordinator {
        Coordinator(blockId: blockId, model: model)
    }

    func makeUIView(context: Context) -> GrowingTextView {
        let textView = GrowingTextView(frame: .zero, textContainer: nil)
        textView.font = UIFont.preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        textView.textContainer.lineFragmentPadding = 0
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        textView.text = text
        textView.placeholder = placeholder
        textView.delegate = context.coordinator
        textView.inputAccessoryView = context.coordinator.makeAccessoryToolbar()
        model.registerTextView(textView, for: blockId)
        return textView
    }

    func updateUIView(_ textView: GrowingTextView, context: Context) {
        context.coordinator.model = model
        // 日本語入力の変換中（markedText）は上書きしない
        if textView.text != text && textView.markedTextRange == nil {
            textView.text = text
            textView.invalidateIntrinsicContentSize()
        }
        if textView.placeholder != placeholder {
            textView.placeholder = placeholder
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: GrowingTextView, context: Context) -> CGSize? {
        var width = proposal.width ?? uiView.bounds.width
        if !width.isFinite || width <= 0 {
            width = UIScreen.main.bounds.width - 32
        }
        let fitting = uiView.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        let lineHeight = (uiView.font ?? UIFont.preferredFont(forTextStyle: .body)).lineHeight
        let minHeight = lineHeight + uiView.textContainerInset.top + uiView.textContainerInset.bottom
        return CGSize(width: width, height: ceil(max(fitting.height, minHeight)))
    }

    static func dismantleUIView(_ uiView: GrowingTextView, coordinator: Coordinator) {
        coordinator.model?.unregisterTextView(uiView, for: coordinator.blockId)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        let blockId: UUID
        weak var model: NoteEditorModel?

        init(blockId: UUID, model: NoteEditorModel) {
            self.blockId = blockId
            self.model = model
        }

        func makeAccessoryToolbar() -> UIToolbar {
            let toolbar = UIToolbar(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: 44))
            toolbar.autoresizingMask = [.flexibleWidth]
            let camera = UIBarButtonItem(title: "📷 カメラで撮って貼る",
                                         primaryAction: UIAction { [weak self] _ in
                                             self?.model?.requestCamera()
                                         })
            let done = UIBarButtonItem(title: "完了",
                                       primaryAction: UIAction { [weak self] _ in
                                           self?.model?.endEditing()
                                       })
            done.style = .done
            toolbar.items = [camera, UIBarButtonItem.flexibleSpace(), done]
            return toolbar
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            model?.textDidBeginEditing(blockId: blockId, location: textView.selectedRange.location)
            DispatchQueue.main.async {
                CaretScroller.scrollCaretIntoView(textView)
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            model?.textDidEndEditing(blockId: blockId)
        }

        func textViewDidChange(_ textView: UITextView) {
            (textView as? GrowingTextView)?.updatePlaceholderVisibility()
            textView.invalidateIntrinsicContentSize()
            model?.updateText(blockId: blockId, text: textView.text ?? "")
            model?.updateCursor(blockId: blockId, location: textView.selectedRange.location)
            DispatchQueue.main.async {
                CaretScroller.scrollCaretIntoView(textView)
            }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard textView.isFirstResponder else { return }
            model?.updateCursor(blockId: blockId, location: textView.selectedRange.location)
        }
    }
}
