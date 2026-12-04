import FolioCore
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
    /// The switch in flight: which Note it is for, so only that Note appearing ends it (not a reload of the
    /// previous Note, or a late preview render of it).
    private static var noteSwitch: (id: Int, note: NoteID, state: OSSignpostIntervalState)?
    private static var lastNoteSwitchID = 0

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

    /// `note` was picked in the list. A switch still in flight is closed as superseded.
    static func noteSwitchBegan(to note: NoteID) {
        if let pending = noteSwitch {
            signposter.endInterval("Switch Note", pending.state, "superseded")
        }
        lastNoteSwitchID += 1
        noteSwitch = (lastNoteSwitchID, note, signposter.beginInterval("Switch Note"))
    }

    /// The switch to `note` in flight, if any. Asynchronous work (the preview render) captures it when it starts
    /// and hands it back to `noteShown`, so a late completion can't end a newer switch to the same Note.
    static func pendingNoteSwitch(to note: NoteID) -> Int? {
        noteSwitch.flatMap { $0.note == note ? $0.id : nil }
    }

    /// `note`'s body is now showing in `surface` ("editor" or "preview"). Ends the switch to `note`, if one is in
    /// flight (and, with `switchID`, only that switch).
    static func noteShown(_ note: NoteID, in surface: StaticString, switchID: Int? = nil) {
        guard let pending = noteSwitch, pending.note == note, switchID == nil || switchID == pending.id else { return }
        signposter.endInterval("Switch Note", pending.state, "\(surface)")
        noteSwitch = nil
    }

    /// The Note didn't open (error, still downloading from iCloud, closed).
    static func noteSwitchAbandoned() {
        guard let pending = noteSwitch else { return }
        signposter.endInterval("Switch Note", pending.state, "abandoned")
        noteSwitch = nil
    }
}
