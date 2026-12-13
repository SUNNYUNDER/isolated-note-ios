import SwiftUI

/// ナビゲーション先。EnvironmentObject の store を使ってモデルを生成する。
struct NoteEditorView: View {
    let noteId: UUID
    @EnvironmentObject private var store: NoteStore

    var body: some View {
        NoteEditorScreen(noteId: noteId, store: store)
    }
}

struct NoteEditorScreen: View {
    @StateObject private var model: NoteEditorModel
    @Environment(\.scenePhase) private var scenePhase

    init(noteId: UUID, store: NoteStore) {
        _model = StateObject(wrappedValue: NoteEditorModel(noteId: noteId, store: store))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                TextField("タイトル", text: $model.title)
                    .font(.title2.weight(.bold))
                    .submitLabel(.next)
                    .onSubmit { model.focusFirstTextBlock() }
                    .padding(.top, 8)

                Divider()

                ForEach(model.blocks) { block in
                    switch block.kind {
                    case .text:
                        BlockTextView(blockId: block.id,
                                      text: block.text,
                                      placeholder: placeholder(for: block),
                                      model: model)
                    case .image:
                        ImageBlockView(fileName: block.imageFileName ?? "",
                                       onTap: { model.openPreview(fileName: block.imageFileName ?? "") },
                                       onDelete: { model.deleteImageBlock(id: block.id) })
                            .padding(.vertical, 4)
                    }
                }

                // 下の余白をタップすると末尾にカーソル
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 240)
                    .contentShape(Rectangle())
                    .onTapGesture { model.focusEnd() }
            }
            .padding(.horizontal, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !model.isEditingText {
                bottomBar
            }
        }
        .overlay {
            if model.isSavingImage {
                ProgressView("画像を保存中…")
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .fullScreenCover(isPresented: $model.showCamera) {
            CameraPicker(
                onCapture: { image in model.handleCapturedImage(image) },
                onCancel: { model.cameraCancelled() },
                onFinish: { model.showCamera = false }
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $model.previewItem) { item in
            ImagePreviewView(fileName: item.fileName)
        }
        .alert("カメラを利用できません", isPresented: $model.showCameraUnavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("この端末ではカメラが使用できません。")
        }
        .alert("画像の保存に失敗しました", isPresented: $model.showSaveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("ストレージの空き容量を確認してください。")
        }
        .onAppear {
            model.autoFocusIfEmpty()
        }
        .onDisappear {
            model.commitNow(saveImmediately: true)
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                model.commitNow(saveImmediately: true)
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            Button {
                model.requestCamera()
            } label: {
                Text("📷 カメラで撮って貼る")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }

    private func placeholder(for block: NoteBlock) -> String? {
        if model.blocks.count == 1 && model.blocks.first?.id == block.id {
            return "ここに入力…"
        }
        return nil
    }
}
