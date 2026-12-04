import SwiftUI

/// Menu commands for organizing and finding Notes: ⌘⇧N new Notebook, ⌘K search.
struct OrganizeCommands: Commands {
    let store: AppStore

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("新建笔记本") { store.isCreatingNotebook = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(store.phase != .ready)
        }
        CommandGroup(after: .textEditing) {
            Button("搜索笔记") { store.isSearchPresented = true }
                .keyboardShortcut("k")
                .disabled(store.phase != .ready)
        }
    }
}
