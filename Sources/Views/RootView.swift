import SwiftUI

enum Route: Hashable {
    case folder(UUID)
    case note(UUID)
}

final class Router: ObservableObject {
    @Published var path = NavigationPath()
}

struct RootView: View {
    @EnvironmentObject private var router: Router

    var body: some View {
        NavigationStack(path: $router.path) {
            FolderContentView(folderId: nil)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .folder(let id):
                        FolderContentView(folderId: id)
                    case .note(let id):
                        NoteEditorView(noteId: id)
                    }
                }
        }
    }
}
