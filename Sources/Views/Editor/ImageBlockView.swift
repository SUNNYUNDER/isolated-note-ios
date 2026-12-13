import SwiftUI

/// 書類内の画像ブロック。タップで全画面プレビュー、右上ボタン／長押しで削除。
struct ImageBlockView: View {
    let fileName: String
    let onTap: () -> Void
    let onDelete: () -> Void

    @State private var showDeleteConfirm = false

    private var thumbnail: UIImage? {
        ImageStorage.shared.thumbnail(for: fileName)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .contextMenu {
                Button {
                    onTap()
                } label: {
                    Label("拡大表示", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("画像を削除", systemImage: "trash")
                }
            }
            .confirmationDialog("この画像を削除しますか？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("削除", role: .destructive) { onDelete() }
                Button("キャンセル", role: .cancel) {}
            }
    }

    @ViewBuilder
    private var content: some View {
        if let image = thumbnail {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 420)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
                .onTapGesture { onTap() }
                .overlay(alignment: .topTrailing) { deleteButton }
        } else {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(.secondarySystemBackground))
                .frame(height: 120)
                .overlay {
                    VStack(spacing: 6) {
                        Image(systemName: "photo")
                            .font(.title)
                        Text("画像が見つかりません")
                            .font(.footnote)
                    }
                    .foregroundStyle(.secondary)
                }
                .overlay(alignment: .topTrailing) { deleteButton }
        }
    }

    private var deleteButton: some View {
        Button {
            showDeleteConfirm = true
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.title2)
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white, Color.black.opacity(0.6))
        }
        .buttonStyle(.plain)
        .padding(6)
        .accessibilityLabel("画像を削除")
    }
}
