import AppKit
import Foundation
import Observation
import Sparkle

/// Sparkle auto-updates. Checks daily against the appcast on the project's GitHub Pages site
/// (SUFeedURL in Info.plist) and installs updates signed with the project's EdDSA key.
@MainActor
@Observable
final class Updater {
    private(set) var canCheckForUpdates = false
    /// A version found by the daily check that the person hasn't looked at yet. The app lives in the
    /// menubar, so Sparkle's window could open unseen behind other apps; the dropdown shows a banner instead.
    var availableVersion: String?
    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private let reminders = GentleReminders()
    @ObservationIgnored private var observation: NSKeyValueObservation?

    init() {
        // Only a bundled build has a feed URL; `swift run` and snapshot runs don't, so leave Sparkle off there.
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: reminders)
        self.controller = controller
        reminders.onChange = { [weak self] version in self?.availableVersion = version }
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let can = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheckForUpdates = can }
        }
    }

    var isAvailable: Bool { controller != nil }

    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() { controller?.checkForUpdates(nil) }

    /// Brings up the update that was found. Checking again shows the pending update in front.
    func installAvailableUpdate() {
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }
}

/// Sparkle's "gentle reminders" for background apps: when a scheduled check finds an update and the app
/// isn't in front, Sparkle leaves showing it to us and we badge the dropdown instead.
private final class GentleReminders: NSObject, SPUStandardUserDriverDelegate {
    var onChange: ((String?) -> Void)?

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        // Let Sparkle show its window only if the app is already in front (e.g. Settings is open).
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !state.userInitiated { onChange?(update.displayVersionString) }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) { onChange?(nil) }

    func standardUserDriverWillFinishUpdateSession() { onChange?(nil) }
}
