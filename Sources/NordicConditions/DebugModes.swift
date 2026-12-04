import AppKit
import NordicCore
import SwiftUI

/// Command-line debug aid, run before the UI starts:
/// `--snapshot <dir>` fetches live conditions, renders the dropdown, the details window (for the
/// featured center and for Snow Mountain Ranch) and Settings to PNGs, then exits.
/// `-menubarCenterID <id>` pins a center for that run only; `--fake` / `--fake-alerts` add demo data.
@MainActor
enum DebugModes {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--snapshot"), index + 1 < args.count else { return }
        snapshot(to: URL(fileURLWithPath: args[index + 1], isDirectory: true))
    }

    private static func snapshot(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        MenuView.maxContentHeight = 4000
        let store = ConditionsStore(startTimer: false)
        let deadline = Date().addingTimeInterval(60)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        } while (store.lastWeatherRefresh == nil || store.isRefreshing || store.isRefreshingWeather) && Date() < deadline
        for center in store.centers {
            let state = store.states[center.id]
            let weather = state?.conditions?.weather.map { "weather: \($0.source), \($0.daily.count) days" } ?? "no weather"
            print("\(center.id): \(state?.conditions != nil ? "ok" : "no data") \(state?.error ?? "") · \(weather) \(state?.conditions?.weatherError ?? "")")
        }

        // History needs a day to build up; with --fake, fake a few changes so the snapshot shows them
        // (the landing page's hero uses this). --fake-alerts also puts two alerts on the pinned center.
        if CommandLine.arguments.contains("--fake") {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: .now))!
        let fakes: [(String, OpenChange)] = [
            ("snow-mountain-ranch", OpenChange(amount: 6.5, unit: .km, since: yesterday)),
            ("eldora", OpenChange(amount: -0.4, unit: .km, since: yesterday)),
            ("frisco", OpenChange(amount: 0, unit: .percentPoints, since: yesterday)),
            ("breckenridge", OpenChange(amount: 0.3, unit: .km, since: yesterday)),
        ]
        for (id, change) in fakes { store.setChangeForSnapshot(change, for: id) }
        }
        if CommandLine.arguments.contains("--fake-alerts") {
        store.setAlertsForSnapshot([
            WeatherAlertInfo(title: "Winter Storm Warning", severity: .severe, source: "National Weather Service",
                             detailsURL: URL(string: "https://weather.gov"), ends: Date().addingTimeInterval(30 * 3600)),
            WeatherAlertInfo(title: "Wind Advisory", severity: .minor, source: "National Weather Service"),
        ], for: UserDefaults.standard.string(forKey: Prefs.menubarCenter) ?? Centers.defaultFeaturedID)
        }

        let updater = Updater()
        // --fake-update shows the update banner.
        if CommandLine.arguments.contains("--fake-update") { updater.availableVersion = "1.2.0" }
        render(MenuView().environment(store).environment(updater), name: "menu", size: CGSize(width: MenuView.width, height: 0), directory: directory)
        render(MenuBarLabel().environment(store).padding(6).background(Color.black), name: "menubar", size: nil, directory: directory)
        let featured = UserDefaults.standard.string(forKey: Prefs.menubarCenter) ?? Centers.defaultFeaturedID
        for id in Set([featured, "snow-mountain-ranch", "breckenridge"]) where store.center(id: id) != nil {
            store.selectedCenterID = id
            render(DetailView().environment(store), name: "detail-\(id)", size: CGSize(width: 1080, height: 1500), directory: directory)
        }
        render(SettingsView().environment(store).environment(Updater()), name: "settings", size: CGSize(width: 460, height: 1500), directory: directory)
        Task { await store.loadDirectory() }
        let directoryDeadline = Date().addingTimeInterval(30)
        repeat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        } while store.directory == nil && store.directoryError == nil && Date() < directoryDeadline
        render(CenterPicker().environment(store), name: "picker", size: nil, directory: directory)
        render(CenterPicker(isWelcome: true).environment(store), name: "picker-welcome", size: nil, directory: directory)
        exit(0)
    }

    /// Renders offscreen. A height of 0 means "fit the content".
    private static func render<V: View>(_ view: V, name: String, size: CGSize?, directory: URL) {
        let host = NSHostingView(rootView: view)
        host.sizingOptions = [.intrinsicContentSize]
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: size?.width ?? 10, height: 10),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        for _ in 0..<3 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            var fitted = host.fittingSize
            if let size {
                fitted.width = size.width
                if size.height > 0 { fitted.height = size.height }
            }
            window.setContentSize(fitted)
            host.frame = NSRect(origin: .zero, size: fitted)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: directory.appendingPathComponent("\(name).png"))
        }
        print("\(name): \(Int(host.bounds.width))x\(Int(host.bounds.height))")
        window.orderOut(nil)
    }
}
