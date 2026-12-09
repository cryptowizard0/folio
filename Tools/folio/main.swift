// The root package's `folio` product (spec #16: build the CLI without packaging the app):
//   swift build --product folio
// All of the CLI lives in Packages/FolioCLI; develop and test it there.
import FolioCLI

CLI.main()
