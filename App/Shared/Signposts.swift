import os

/// Points of Interest signposts for the performance check (ticket #8, docs/perf.md). They show up in the
/// "Points of Interest" track of Instruments' App Launch and Time Profiler templates, so the spec's numbers can be
/// read off directly instead of being hunted for in a call tree:
///
/// - **Launch to editable** (interval): from `AppStore` creation to the Note lists being on screen with the Vault
///   open, i.e. the user can pick a Note or press ⌘N. Process start → `AppStore` creation is the App Launch
///   template's own "process launch" phase; add the two for the cold-start figure (target ≤ 500 ms).
/// - **Switch Note** (interval): from picking a Note in the list to its body being in the editor (Edit / Split) or
///   rendered in the preview (Preview), whichever shows first (target ≤ 50 ms).
/// - **Preview render** (interval): Markdown → HTML → page updated, for every preview refresh.
///
/// Signposts cost next to nothing when Instruments isn't recording.
@MainActor
enum Signposts {
    static let signposter = OSSignposter(subsystem: "io.github.cryptowizard0.folio", category: .pointsOfInterest)

    private static var launch: OSSignpostIntervalState?
    private static var launchStarted = false
    private static var noteSwitch: OSSignpostIntervalState?

    /// Called once, when the app's store is created.
    static func appDidStart() {
        guard !launchStarted else { return }
        launchStarted = true
        launch = signposter.beginInterval("Launch to editable")
    }

    /// The Vault is open and its lists are on screen. Only the first call after launch counts: reopening a Vault
    /// later (Settings) doesn't start or end anything.
    static func readyToEdit() {
        guard let state = launch else { return }
        signposter.endInterval("Launch to editable", state)
        signposter.emitEvent("Ready to edit")
        launch = nil
    }

    /// A Note was picked in the list. A switch still in flight is closed as superseded.
    static func noteSwitchBegan() {
        if let state = noteSwitch {
            signposter.endInterval("Switch Note", state, "superseded")
        }
        noteSwitch = signposter.beginInterval("Switch Note")
    }

    /// The picked Note's body is showing in `surface` ("editor" or "preview").
    static func noteSwitchShown(in surface: StaticString) {
        guard let state = noteSwitch else { return }
        signposter.endInterval("Switch Note", state, "\(surface)")
        noteSwitch = nil
    }

    /// The Note didn't open (error, still downloading from iCloud, closed).
    static func noteSwitchAbandoned() {
        guard let state = noteSwitch else { return }
        signposter.endInterval("Switch Note", state, "abandoned")
        noteSwitch = nil
    }
}
