import AppKit
import NordicCore

/// Publishes the menubar center's conditions to Notchbar, a separate app that shows menubar items hidden
/// behind the notch. Notchbar reads one small JSON file per app from a folder it creates itself.
@MainActor
enum NotchbarBridge {
    private static let fileName = "nordic-conditions.json"
    /// Notchbar ignores the file this long after its last write, so a crash doesn't leave old data on show.
    private static let ttl: TimeInterval = 900

    private static var lastWritten: Data?
    private static var lastWriteDate = Date.distantPast

    private struct Payload: Encodable {
        var bundleId: String?
        var title = "Nordic Conditions"
        var text: String
        var detail: String
        /// Opened when the Notchbar row is clicked; handled by `MenuBarLabel`.
        var action = "nordicconditions://open"
        var ttl: TimeInterval
        /// 0...1, drawn as a bar on the Notchbar card: the share of trails open.
        var progress: Double?
        var tint = "cyan"
        /// The menubar glyph, which Notchbar draws in place of the app icon.
        var symbol = GaugeStyle.glyph
        /// Something worth interrupting for. Notchbar opens by itself to show each `id` once.
        var alert: Alert?

        struct Alert: Encodable {
            var id: String
            var text: String
            var detail: String?
            var actions: [Button] = [.init(title: "Got it")]

            struct Button: Encodable {
                var title: String
                /// Absent on a button that only closes the moment.
                var url: String?
            }
        }
        /// What's going on, for Ohm, Notchbar's desktop pet. Not shown in the notch.
        var activity: [Activity]?

        struct Activity: Encodable {
            /// Notchbar acts out each `id` once. The same as the alert's, when there's one about it.
            var id: String
            /// Always news: there's nothing here to wait for.
            var state: String
            var kind = "snow"
            var title: String?
            var url: String?
        }
    }

    private static var lastAlert: Payload.Alert?
    private static var lastGrooming: Payload.Activity?
    private static var lastSnowfall: Payload.Activity?
    /// The new snow, in inches, at which the center's day counts as a snowy one.
    private static let freshSnow = 1.0
    private static var lastSnow: (center: String, inches: Double)?
    private static var lastGroomed: (center: String, date: Date)?

    /// Whether Notchbar is still installed. Its folder outlives it, so the folder alone would keep
    /// this app writing files for nobody after Notchbar has been removed.
    private static var notchbarInstalled: Bool {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.jeremyfields.Notchbar") else { return false }
        return !app.path.contains("/.Trash/")
    }

    /// Notchbar's folder, or nil when Notchbar isn't installed. We never create it: without Notchbar this
    /// app should leave nothing behind. Checked on every publish, so installing Notchbar later just works.
    private static var folder: URL? {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Notchbar/items", directoryHint: .isDirectory)
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue && notchbarInstalled ? url : nil
    }

    /// Called after every refresh and on the app's minute tick. Writes when the data changed, and often
    /// enough otherwise to stay inside `ttl`.
    static func publish(_ store: ConditionsStore) {
        guard let folder else { return }
        let centerID = UserDefaults.standard.string(forKey: Prefs.menubarCenter) ?? Centers.defaultFeaturedID
        let center = store.centerOrFirst(id: centerID)
        let state = store.states[center.id]
        let status = CenterLine.text(state)

        var text = status
        var detail = [center.shortName]
        if let c = state?.conditions {
            text = [Fmt.percent(c.percentOpen), "❄︎ " + Fmt.inches(c.snow24hIn).replacingOccurrences(of: "\"", with: "″"),
                    Fmt.degrees(c.weather?.temperatureF)].joined(separator: "\u{2002}")
            detail.append(status)
            if let open = c.kmOpen, let total = c.kmTotal {
                detail.append("\(Fmt.km(open).replacingOccurrences(of: " km", with: "")) of \(Fmt.km(total))")
            }
        }
        var payload = Payload(bundleId: Bundle.main.bundleIdentifier, text: text,
                              detail: detail.joined(separator: " · "), ttl: ttl,
                              progress: state?.conditions?.percentOpen.map { min(max($0, 0), 1) })
        // Fresh grooming at the menubar center: a newer groom time than the last one seen, from today.
        // Nothing is raised on the first reading, or when the menubar center changes.
        if let groomed = state?.conditions?.lastGroomed {
            if let last = lastGroomed, last.center == center.id, groomed > last.date, Calendar.current.isDateInToday(groomed) {
                lastAlert = .init(id: "groomed-\(center.id)-\(Int(groomed.timeIntervalSince1970))",
                                  text: "Fresh grooming at \(center.shortName)", detail: detail.dropFirst().joined(separator: " · "))
                lastGrooming = lastAlert.map { .init(id: $0.id, state: "news", title: $0.text, url: payload.action) }
            }
            lastGroomed = (center.id, groomed)
        }
        // Fresh snow there: the 24-hour total passing an inch, once a day. No alert, only Ohm in a beanie.
        if let inches = state?.conditions?.snow24hIn {
            if let last = lastSnow, last.center == center.id, last.inches < freshSnow, inches >= freshSnow {
                let day = Int(Calendar.current.startOfDay(for: .now).timeIntervalSince1970)
                lastSnowfall = .init(id: "snow-\(center.id)-\(day)", state: "news", title: "Fresh snow at \(center.shortName)", url: payload.action)
            }
            lastSnow = (center.id, inches)
        }
        payload.alert = lastAlert
        let news = [lastGrooming, lastSnowfall].compactMap { $0 }
        payload.activity = news.isEmpty ? nil : news
        guard let data = try? JSONEncoder().encode(payload) else { return }
        guard data != lastWritten || lastWriteDate < .now.addingTimeInterval(-ttl / 3) else { return }
        do {
            try data.write(to: folder.appending(path: fileName), options: .atomic)
            lastWritten = data
            lastWriteDate = .now
        } catch {
            NSLog("Nordic Conditions: couldn't publish to Notchbar: \(error.localizedDescription)")
        }
    }

    /// On quit, so Notchbar falls back to reading the menubar item straight away.
    static func remove() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: fileName))
    }
}
