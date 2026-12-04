import Foundation
import FolioCore

/// Organizing and finding Notes (ticket #4): Notebooks, moving, Pinned, the Trash and ⌘K search.
/// Every Vault call goes through `worker`, after `saveAll()` so pending edits land first.
extension AppStore {
    // MARK: - Notebooks

    func createNotebook(named name: String) {
        guard let worker else { return }
        worker.submit({ try $0.createNotebook(named: name) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let notebook):
                sidebarSelection = .notebook(notebook.name)
                Task { await self.reloadLists() }
            case .failure(let error):
                errorMessage = "无法新建笔记本：\(error.localizedDescription)"
            }
        }
    }

    func renameNotebook(_ name: String, to newName: String) {
        guard let worker else { return }
        saveAll()
        worker.submit({ try $0.renameNotebook(name, to: newName) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let notebook):
                let oldPrefix = "Notebooks/\(name)/", newPrefix = "Notebooks/\(notebook.name)/"
                let reopen = openNote.flatMap { note in
                    note.id.path.hasPrefix(oldPrefix) ? NoteID(path: newPrefix + note.id.path.dropFirst(oldPrefix.count)) : nil
                }
                if sidebarSelection == .notebook(name) { sidebarSelection = .notebook(notebook.name) }
                Task {
                    await self.reloadLists()
                    // The open Note's path changed with its folder: keep editing it under its new id.
                    if let reopen, let note = self.notes.first(where: { $0.id == reopen }) {
                        self.show(note, body: self.body)
                    }
                }
            case .failure(let error):
                errorMessage = "无法重命名笔记本：\(error.localizedDescription)"
            }
        }
    }

    func deleteNotebook(_ name: String) {
        guard let worker else { return }
        saveAll()
        worker.submit({ try $0.deleteNotebook(name) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                if openNote?.notebook == name { closeNote() }
                if sidebarSelection == .notebook(name) { sidebarSelection = .allNotes }
                Task { await self.reloadLists() }
            case .failure(let error):
                errorMessage = "无法删除笔记本：\(error.localizedDescription)"
            }
        }
    }

    // MARK: - Notes

    /// Drag onto a sidebar Notebook, or "移动到…".
    func move(_ id: NoteID, to notebook: String) {
        guard let worker else { return }
        saveAll()
        worker.submit({ try $0.move(id, to: notebook) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let moved):
                if openNote?.id == id {
                    if case .notebook(let shown) = sidebarSelection, shown != notebook {
                        closeNote()
                    } else {
                        show(moved, body: body)
                    }
                }
                Task { await self.reloadLists() }
            case .failure(let error):
                errorMessage = "无法移动笔记：\(error.localizedDescription)"
            }
        }
    }

    func delete(_ id: NoteID) {
        guard let worker else { return }
        saveAll()
        worker.submit({ try $0.delete(id) }) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                if openNote?.id == id { closeNote() }
                Task { await self.reloadLists() }
            case .failure(let error):
                errorMessage = "无法删除笔记：\(error.localizedDescription)"
            }
        }
    }

    func togglePinned(_ note: Note) {
        guard let worker else { return }
        let pinned = !note.isPinned
        worker.submit({ try $0.setPinned(pinned, for: note.id) }) { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result { errorMessage = "无法置顶：\(error.localizedDescription)" }
            Task { await self.reloadLists() }
        }
    }

    // MARK: - Trash

    func restore(_ item: TrashItem) {
        guard let worker else { return }
        worker.submit({ try $0.restore(item.id) }) { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result { errorMessage = "无法恢复：\(error.localizedDescription)" }
            Task { await self.reloadLists() }
        }
    }

    func emptyTrash() {
        guard let worker else { return }
        worker.submit({ try $0.emptyTrash() }) { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result { errorMessage = "无法清空废纸篓：\(error.localizedDescription)" }
            Task { await self.reloadLists() }
        }
    }

    // MARK: - Search

    static let searchDebounce: Duration = .milliseconds(120)

    func searchQueryChanged() {
        searchTask?.cancel()
        let query = searchQuery
        guard let worker, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            searchResults = nil
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: Self.searchDebounce)
            guard !Task.isCancelled else { return }
            do {
                let results = try await worker.run { try $0.search(query) }
                guard !Task.isCancelled, query == searchQuery else { return }
                searchResults = results
            } catch {
                errorMessage = "搜索失败：\(error.localizedDescription)"
            }
        }
    }

    /// Opens a search result: shows its Notebook (or All notes) and selects the Note.
    func open(_ hit: NoteSearchHit) {
        isSearchPresented = false
        saveAll()
        sidebarSelection = hit.note.notebook.map(SidebarItem.notebook) ?? .allNotes
        Task {
            await reloadLists()
            select(hit.id)
        }
    }
}
