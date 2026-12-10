import Foundation

/// How the open Note is shown: Edit, Preview or Split. New Notes always open in Edit; existing Notes open in
/// the mode last chosen on this Mac (`lastChosen`, device-local in UserDefaults).
enum ViewMode: String, CaseIterable, Identifiable {
    case edit
    case preview
    case split

    var id: Self { self }

    var title: String {
        switch self {
        case .edit: "编辑"
        case .preview: "预览"
        case .split: "分栏"
        }
    }

    var systemImage: String {
        switch self {
        case .edit: "pencil"
        case .preview: "eye"
        case .split: "rectangle.split.2x1"
        }
    }

    /// ⌘1 / ⌘2 / ⌘3.
    var shortcut: Character {
        switch self {
        case .edit: "1"
        case .preview: "2"
        case .split: "3"
        }
    }

    var showsEditor: Bool { self != .preview }
    var showsPreview: Bool { self != .edit }

    private static let defaultsKey = "viewMode"

    /// The mode the user last picked on this Mac.
    static var lastChosen: ViewMode {
        get { UserDefaults.standard.string(forKey: defaultsKey).flatMap(ViewMode.init(rawValue:)) ?? .edit }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }
}

/// Device-local editor and preview preferences (UserDefaults keys, used with `@AppStorage`).
enum EditorPreferences {
    static let editorFontSizeKey = "editorFontSize"
    static let previewFontSizeKey = "previewFontSize"
    static let defaultEditorFontSize = 14.0
    static let defaultPreviewFontSize = 16.0
    static let fontSizeRange = 10.0...32.0
}

/// Where the bundled preview page (preview.html, CSS, JS) lives: Contents/Resources/Preview (a folder reference) in
/// the Xcode app. The SwiftPM dev build has no resource bundle (its target is App/ alone, see Package.swift, #15), so
/// it reads Resources/Preview straight from the source tree it was built from.
enum AppResources {
    static var previewDirectory: URL? {
        #if SWIFT_PACKAGE
        // This file is App/Shared/ViewMode.swift.
        return URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Resources/Preview", directoryHint: .isDirectory)
        #else
        return Bundle.main.url(forResource: "Preview", withExtension: nil)
        #endif
    }
}
