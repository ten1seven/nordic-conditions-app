import Foundation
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
        var ttl: TimeInterval
    }

    /// Notchbar's folder, or nil when Notchbar isn't installed. We never create it: without Notchbar this
    /// app should leave nothing behind. Checked on every publish, so installing Notchbar later just works.
    private static var folder: URL? {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Notchbar/items", directoryHint: .isDirectory)
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue ? url : nil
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
        let payload = Payload(bundleId: Bundle.main.bundleIdentifier, text: text,
                              detail: detail.joined(separator: " · "), ttl: ttl)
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
