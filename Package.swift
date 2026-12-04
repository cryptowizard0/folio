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
            exclude: ["Packages", "docs", "README.md", "GLOSSARY.md", "CLAUDE.md", "project.yml"],
            sources: ["App"],
            resources: [.copy("Resources/Preview")]
        ),
    ]
)
