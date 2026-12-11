import AppKit
import SwiftUI

@main
struct FolioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: AppStore
    /// The preview. Its web view is created the first time a Note is shown in Preview or Split, not at launch.
    @State private var preview = PreviewController()
    /// The AI providers and the global default (Settings › AI; read by the AI sidebar).
    @State private var ai: AIConfiguration
    /// The AI sidebar beside the open Note.
    @State private var aiSidebar: AIStore

    init() {
        Signposts.launchStep("FolioApp init")
        Signposts.appDidStart()
        let store = AppStore()
        let ai = AIConfiguration()
        _store = State(initialValue: store)
        _ai = State(initialValue: ai)
        _aiSidebar = State(initialValue: AIStore(store: store, configuration: ai))
    }

    var body: some Scene {
        Window("Folio", id: "main") {
            RootView()
                .environment(store)
                .environment(preview)
                .environment(ai)
                .environment(aiSidebar)
                .task {
                    appDelegate.store = store
                    Signposts.launchStep("window task: launch()")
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
            CommandGroup(before: .toolbar) {
                ForEach(ViewMode.allCases) { mode in
                    Button(mode.title) { store.chooseViewMode(mode) }
                        .keyboardShortcut(KeyEquivalent(mode.shortcut))
                        .disabled(store.openNote == nil)
                }
                Divider()
                Button(aiSidebar.isPresented ? "隐藏 AI 侧栏" : "显示 AI 侧栏") { aiSidebar.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .disabled(!aiSidebar.isAvailable)
                Divider()
            }
        }

        Settings {
            SettingsView()
                .environment(store)
                .environment(ai)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor var store: AppStore?

    #if SWIFT_PACKAGE
    /// The SwiftPM dev build is a bare executable, not an `.app` bundle, so macOS neither gives it a Dock icon
    /// nor brings it to the front. The Xcode-built app doesn't need this.
    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }
    #endif

    @MainActor
    func applicationWillTerminate(_ notification: Notification) {
        store?.saveAllAndWait()
    }

    @MainActor
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
