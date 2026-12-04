import SwiftUI
import FolioCore

/// The Trash: deleted Notes, Notebooks and Books with their deletion time. Restore puts an item back where it was;
/// "清空废纸篓" deletes everything for good. Items older than 30 days are purged at launch.
struct TrashView: View {
    @Environment(AppStore.self) private var store
    @State private var confirmsEmpty = false

    var body: some View {
        List {
            ForEach(store.trashItems) { item in
                TrashRow(item: item)
                    .contextMenu {
                        Button("恢复", systemImage: "arrow.uturn.backward") { store.restore(item) }
                    }
            }
        }
        .overlay {
            if store.trashItems.isEmpty {
                ContentUnavailableView("废纸篓是空的", systemImage: "trash", description: Text("删除的笔记、笔记本和书会在这里保留 30 天"))
            }
        }
        .navigationTitle("废纸篓")
        .toolbar {
            ToolbarItem {
                Button("清空废纸篓", systemImage: "trash.slash") { confirmsEmpty = true }
                    .disabled(store.trashItems.isEmpty)
                    .help("永久删除废纸篓里的所有内容")
            }
        }
        .confirmationDialog("清空废纸篓？", isPresented: $confirmsEmpty) {
            Button("清空", role: .destructive) { store.emptyTrash() }
        } message: {
            Text("废纸篓里的 \(store.trashItems.count) 项会被永久删除，无法恢复。")
        }
    }
}

struct TrashRow: View {
    @Environment(AppStore.self) private var store
    let item: TrashItem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.headline)
                    .lineLimit(1)
                Text("原位置：\(location)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("删除于 \(item.deletedAt.formatted(.dateTime.year().month().day().hour().minute()))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button("恢复") { store.restore(item) }
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 3)
    }

    private var icon: String {
        switch item.kind {
        case .notebook: "book.closed"
        case .note: "doc.text"
        case .book: "book"
        }
    }

    /// Where a restore puts it: the Notebook (and sub-folder) of a Note, or the Notebook list.
    private var location: String {
        let directory = (item.originalPath as NSString).deletingLastPathComponent
        let prefix = "Notebooks/"
        if item.kind == .book { return "书架" }
        guard item.kind == .note, directory.hasPrefix(prefix) else { return item.kind == .notebook ? "笔记本" : "全部笔记" }
        return String(directory.dropFirst(prefix.count))
    }
}
