import AppKit
import SwiftUI

@main
struct FolioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = AppStore()

    var body: some Scene {
        Window("Folio", id: "main") {
            RootView()
                .environment(store)
                .task {
                    appDelegate.store = store
                    store.launch()
                }
                // Autosave triggers besides the 1 s debounce: app or window losing focus, window closing.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    store.saveAll()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                    store.saveAll()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
                    store.saveAll()
                }
                // Catch up with external changes made while Folio was in the background.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    store.appDidBecomeActive()
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建笔记") { store.createNote() }
                    .keyboardShortcut("n")
                    .disabled(store.phase != .ready)
            }
            OrganizeCommands(store: store)
            BookCommands(store: store)
        }

        Settings {
            SettingsView()
                .environment(store)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor var store: AppStore?

    @MainActor
    func applicationWillTerminate(_ notification: Notification) {
        store?.saveAllAndWait()
    }

    @MainActor
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
