// swift-tools-version: 6.1
// DEV-ONLY: compile-checks App/ with SwiftPM on machines without Xcode:
//   LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib" swift build --product FolioDevApp
// The shipping app is built from project.yml (XcodeGen + xcodebuild). The binary built here is
// unsandboxed and has no bundle ID: use it for compile checks only.
//
// Also provides the `folio` CLI for development (spec #16):
//   LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib" swift build --product folio
// The CLI itself (and its tests) is the Packages/FolioCLI package; this is just its entry point.
import PackageDescription

let package = Package(
    name: "FolioDev",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "folio", targets: ["FolioCLIMain"]),
    ],
    dependencies: [
        .package(path: "Packages/FolioKit"),
        .package(path: "Packages/FolioCLI"),
    ],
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
                "Skills", // the user Skill (bundled into Folio.app by project.yml)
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
        // Spec #16: the `folio` CLI. Its code and tests are in Packages/FolioCLI.
        .executableTarget(
            name: "FolioCLIMain",
            dependencies: [.product(name: "FolioCLI", package: "FolioCLI")],
            path: "Tools/folio"
        ),
    ]
)
