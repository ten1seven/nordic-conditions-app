import AppKit
import NordicCore

/// Opens a new GitHub issue with the environment filled in, like the Yield app's ladybug button.
/// The person describes the problem; the app adds what it knows that helps reproduce it.
@MainActor
enum BugReport {
    static let newIssueURL = URL(string: "https://github.com/ten1seven/nordic-conditions-app/issues/new")!

    static func open(store: ConditionsStore, featuredID: String) {
        var components = URLComponents(url: newIssueURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "labels", value: "bug"),
            URLQueryItem(name: "body", value: body(store: store, featuredID: featuredID)),
        ]
        if let url = components?.url { NSWorkspace.shared.open(url) }
    }

    static func body(store: ConditionsStore, featuredID: String) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let featured = store.centerOrFirst(id: featuredID)

        // One line per followed center: where its data came from and anything that failed.
        let centers = store.centers.map { center -> String in
            let state = store.states[center.id]
            var parts = [center.isCustom ? "custom source" : "Nordic Pulse"]
            parts.append("weather: \(state?.conditions?.weather?.source ?? "none")")
            if let error = state?.error { parts.append("error: \(error)") }
            if let error = state?.conditions?.weatherError { parts.append("weather error: \(error)") }
            return "  - \(center.name) (\(center.id)): " + parts.joined(separator: "; ")
        }.joined(separator: "\n")

        return """
        ## What happened?
        <!-- Describe what you saw, what you expected, and the steps to reproduce. A screenshot helps. -->


        ## Environment (auto-filled)
        - **Nordic Conditions**: \(version) (build \(build))
        - **macOS**: \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)
        - **Menubar center**: \(featured.name)
        - **Last trail refresh**: \(store.lastRefresh.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "never")
        - **Last weather refresh**: \(store.lastWeatherRefresh.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "never")
        - **Centers**:
        \(centers)
        """
    }
}
