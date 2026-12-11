// swift-tools-version: 6.1
import PackageDescription

// FolioKit must stay free of AppKit/UIKit so a future iOS app can reuse it.
let package = Package(
    name: "FolioKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "FolioCore", targets: ["FolioCore"]),
        .library(name: "FolioEditor", targets: ["FolioEditor"]),
        .library(name: "FolioReader", targets: ["FolioReader"]),
        .library(name: "FolioAI", targets: ["FolioAI"]),
    ],
    dependencies: [
        // swift-cmark has no semver tags. Pinned to a revision of its `gfm` branch (not `branch: "gfm"`)
        // so resolution never needs the network once the repo is cached.
        .package(url: "https://github.com/swiftlang/swift-cmark.git", revision: "437611671145d47e6d9679761b8a5987766f4ae5"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.1"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.21"),
    ],
    targets: [
        .target(name: "FolioCore", dependencies: [
            "FolioReader", // Book state model, EPUB/PDF metadata for Book import
            .product(name: "GRDB", package: "GRDB.swift"),
        ]),
        .target(name: "FolioEditor", dependencies: [
            .product(name: "cmark-gfm", package: "swift-cmark"),
            .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
        ]),
        .target(name: "FolioReader", dependencies: [
            .product(name: "ZIPFoundation", package: "ZIPFoundation"),
        ]),
        // Model access and the AI sidebar's conversation (docs/dev/ai.md §3.2): Foundation only, it knows text, not Notes.
        .target(name: "FolioAI"),
        .testTarget(name: "FolioCoreTests", dependencies: [
            "FolioCore",
            .product(name: "ZIPFoundation", package: "ZIPFoundation"), // builds EPUB fixtures
        ]),
        .testTarget(name: "FolioAITests", dependencies: ["FolioAI"]),
        .testTarget(name: "FolioEditorTests", dependencies: ["FolioEditor"]),
        .testTarget(name: "FolioReaderTests", dependencies: ["FolioReader"], resources: [.copy("Fixtures")]), // sample EPUBs
    ]
)
