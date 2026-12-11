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
                .product(name: "FolioAI", package: "FolioKit"),
            ],
            // Not the repo root (#15): SwiftPM walks a target's whole directory to notice new files, and `exclude`
            // doesn't stop that walk. From the root it reached Xcode's build/ and Packages/*/.build, whose GRDB
            // checkouts hold a symlink cycle (Tests/CustomSQLite/GRDB -> ../..), and .build/build.db grew by
            // gigabytes before compiling started. So there are no SwiftPM resources either (they must sit inside the
            // target's directory): the dev build reads Resources/Preview from the source tree (`AppResources`).
            path: "App"
        ),
        // Ticket #8: times Vault-layer operations on a large Vault (docs/dev/perf.md). Build with -c release.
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
