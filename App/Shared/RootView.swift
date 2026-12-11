import SwiftUI
import FolioCore

/// Chooses between the Vault picker prompt and the three-column main window.
struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Group {
            switch store.phase {
            case .launching:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .needsVault(let vaultWasMissing):
                ChooseVaultView(vaultWasMissing: vaultWasMissing)
            case .ready:
                if store.sidebarSelection.showsBooks {
                    BookshelfMainView() // ticket #6: columns 2 and 3 merge into the reading area
                } else {
                    MainView()
                }
            }
        }
        .frame(minWidth: 760, minHeight: 460)
        .tint(Theme.accent)
        .alert("出错了", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("好") { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

struct ChooseVaultView: View {
    @Environment(AppStore.self) private var store
    let vaultWasMissing: Bool

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: vaultWasMissing ? "folder.badge.questionmark" : "folder")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text(vaultWasMissing ? "找不到上次的 Vault" : "欢迎使用 Folio")
                .font(.title2.bold())
            Text(vaultWasMissing
                 ? "原来的文件夹可能被移动或删除了。请重新选择 Vault 所在的文件夹。"
                 : "选择一个文件夹作为 Vault，你的笔记和书都以普通文件的形式存放在这里。\n建议放在 iCloud Drive 的「Folio」文件夹中，由系统负责同步。")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("选择 Vault…") { store.chooseVault() }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Evernote-style three columns: Notebooks → Note list → editor.
struct MainView: View {
    @Environment(AppStore.self) private var store
    @Environment(AIStore.self) private var ai

    var body: some View {
        @Bindable var store = store
        @Bindable var ai = ai
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 300)
        } content: {
            Group {
                if store.sidebarSelection == .trash {
                    TrashView()
                } else {
                    NoteListView()
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 420)
        } detail: {
            NoteEditorView()
                .inspector(isPresented: $ai.isPresented) {
                    AISidebarView()
                        .inspectorColumnWidth(min: 300, ideal: 320, max: 360)
                }
        }
        .sheet(isPresented: $store.isSearchPresented) {
            SearchView()
        }
    }
}
