// swift-tools-version: 6.1
import PackageDescription

// The `folio` command-line tool (spec #16, ADR 0002). Only this package depends on swift-argument-parser;
// FolioKit and the app don't.
//
// - `FolioCLI`: every command, the Vault discovery chain and the output / error protocol. The app bundle (#21)
//   and the root package's `folio` product link this library.
// - `folio`: the executable (one line). Not declared as a product on purpose: the root package declares the
//   `folio` product, and two products of that name in one package graph would be ambiguous.
// - `FolioCLITests`: black-box tests that run the built `folio` binary.
//
// Build and test here, not at the repository root (issue #15): `swift test`.
let package = Package(
    name: "FolioCLI",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FolioCLI", targets: ["FolioCLI"]),
    ],
    dependencies: [
        .package(path: "../FolioKit"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
    ],
    targets: [
        .target(name: "FolioCLI", dependencies: [
            .product(name: "FolioCore", package: "FolioKit"),
            .product(name: "FolioReader", package: "FolioKit"), // BookID, Reading position
            .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]),
        .executableTarget(name: "folio", dependencies: ["FolioCLI"]),
        .testTarget(name: "FolioCLITests", dependencies: [
            "folio", // built before the tests, which run it as a subprocess
            "FolioCLI", // for the few checks of the entry point's error mapping that no command can trigger
            .product(name: "FolioCore", package: "FolioKit"), // for tests that play Folio.app next to the CLI
        ]),
    ]
)
