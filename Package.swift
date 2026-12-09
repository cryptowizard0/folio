// swift-tools-version: 6.1
// DEV-ONLY: compile-checks App/ with SwiftPM on machines without Xcode:
//   LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib" swift build --product FolioDevApp
// The shipping app is built from project.yml (XcodeGen + xcodebuild). The binary built here is
// unsandboxed and has no bundle ID: use it for compile checks only.
import PackageDescription

let package = Package(
    name: "FolioDev",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "Packages/FolioKit")],
    targets: [
        .executableTarget(
            name: "FolioDevApp",
            dependencies: [
                .product(name: "FolioCore", package: "FolioKit"),
                .product(name: "FolioEditor", package: "FolioKit"),
                .product(name: "FolioReader", package: "FolioKit"),
            ],
            path: ".",
            exclude: [
                "Packages", "docs", "README.md", "GLOSSARY.md", "CLAUDE.md", "project.yml", "Tools", "scripts",
                // Xcode's outputs (gitignored): build/ holds package checkouts with their own resources.
                "build", "Folio.xcodeproj", "Config",
                // The app icon is compiled by Xcode's asset catalog step only.
                "Resources/Assets.xcassets",
            ],
            sources: ["App"],
            resources: [.copy("Resources/Preview")]
        ),
        // Ticket #8: times Vault-layer operations on a large Vault (docs/perf.md). Build with -c release.
        .executableTarget(
            name: "FolioPerf",
            dependencies: [.product(name: "FolioCore", package: "FolioKit")],
            path: "Tools/FolioPerf"
        ),
    ]
)
