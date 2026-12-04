import Foundation
import SwiftUI
import FolioCore

/// Covers the editor while the open Note is still downloading from iCloud, so nothing can be typed into it.
struct DownloadingNoteView: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            ProgressView("下载中…")
        }
    }
}

/// Ticket #5: changes made outside Folio (Obsidian, Finder, iCloud sync) flow into the lists and the open Note.
/// Both sources — the VaultWatcher, and the check at launch / when the app becomes active — go through
/// `reconcileExternalChanges(_:)`, which calls the Vault's one reconciliation entry point.
extension AppStore {
    func startWatching(_ root: URL) {
        stopWatching()
        watcher = VaultWatcher(root: root) { [weak self] scope in
            Task { @MainActor in await self?.reconcileExternalChanges(scope) }
        }
    }

    func stopWatching() {
        watcher?.stop()
        watcher = nil
    }

    /// The app became active: catch up with anything the watcher missed while Folio was in the background.
    func appDidBecomeActive() {
        guard phase == .ready else { return }
        Task { await catchUpWithDisk() }
    }

    /// At launch and on becoming active: the Vault's quick check for changes runs beside the worker's queue, so
    /// opening, saving and searching Notes aren't held up while it looks at every file; then only what it found
    /// is reconciled on the queue.
    func catchUpWithDisk() async {
        guard let worker, !isCheckingForChanges else { return }
        isCheckingForChanges = true
        defer { isCheckingForChanges = false }
        do {
            let scope = try await worker.runAlongside { try $0.checkForChanges() }
            await reconcileExternalChanges(scope)
        } catch {
            report(error, "无法同步外部改动")
        }
    }

    /// Reconciles `scope`, telling the Vault about the open Note's unsaved edits, then updates the lists
    /// and the editor: a silent reload when the open Note changed and has no unsaved edits; when it does,
    /// the Vault has already kept the local text and saved the external version as a Conflict copy.
    func reconcileExternalChanges(_ scope: ReconcileScope) async {
        guard let worker else { return }
        let unsaved: [NoteID: String]
        if hasUnsavedEdits, let openNote { unsaved = [openNote.id: body] } else { unsaved = [:] }
        do {
            let changes = try await worker.run { try $0.reconcile(scope, unsavedEdits: unsaved) }
            await apply(changes, unsavedEdits: unsaved)
        } catch {
            report(error, "无法同步外部改动")
        }
        await reloadLists()
    }

    /// The open Note's text, or `nil` if iCloud is still downloading it: then the Note is shown as
    /// "下载中" (no input) until a reconcile reports it, or finds it downloaded.
    func loadBody(of note: Note, from worker: VaultWorker) async throws -> String? {
        let id = note.id
        let state = try await worker.run { $0.downloadState(of: id) }
        guard state == .local else {
            guard !Task.isCancelled else { return nil }
            show(note, body: "")
            openNoteIsDownloading = true
            return nil
        }
        return try await worker.run { try $0.body(of: id) }
    }

    private func apply(_ changes: [VaultChange], unsavedEdits: [NoteID: String]) async {
        guard let open = openNote else { return }
        for change in changes {
            switch change {
            case .noteRemoved(open.id):
                // Deleted or renamed elsewhere (a rename arrives as remove + add) with nothing unsaved: the old
                // path is gone. With unsaved edits the Vault keeps the Note instead (`.unsavedEditsKept`).
                closeNote()
                return
            case .conflictCopyCreated(_, of: open.id), .unsavedEditsKept(open.id):
                // The Vault saved the text we sent; anything typed since is still unsaved.
                if let sent = unsavedEdits[open.id], sent == body { hasUnsavedEdits = false }
            default:
                break
            }
        }
        if openNoteIsDownloading || changes.contains(.noteModified(open.id)) {
            await reloadOpenNoteIfUntouched(open)
        }
    }

    /// Re-reads the open Note from disk unless the user has edited it in the meantime (or switched Notes).
    private func reloadOpenNoteIfUntouched(_ note: Note) async {
        guard let worker, !hasUnsavedEdits else { return }
        do {
            guard let body = try await loadBody(of: note, from: worker),
                  openNote?.id == note.id, !hasUnsavedEdits else { return }
            let draft = titleDraft
            show(note, body: body)
            titleDraft = draft // keep an uncommitted title edit
        } catch {
            report(error, "无法重新载入笔记")
        }
    }
}
