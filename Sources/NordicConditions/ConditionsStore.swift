import AppKit
import NordicCore
import Observation

struct CenterState {
    var conditions: CenterConditions?
    var error: String?
    /// Open terrain now versus the last earlier day on record.
    var change: OpenChange?
}

@MainActor
@Observable
final class ConditionsStore {
    private(set) var states: [String: CenterState] = [:]
    /// Reading the centers' reports (trails and grooming).
    private(set) var isRefreshing = false
    private(set) var isRefreshingWeather = false
    private(set) var lastGroomingRefresh: Date?
    private(set) var lastWeatherRefresh: Date?
    /// The most recent refresh of either kind.
    var lastRefresh: Date? { [lastGroomingRefresh, lastWeatherRefresh].compactMap { $0 }.max() }

    /// Apple's attribution for WeatherKit data, shown wherever its weather appears.
    private(set) var weatherAttribution: WeatherKitSource.Attribution?
    /// The centers the user follows, alphabetical. Never empty.
    private(set) var centers: [Center]
    /// The center shown in the detail window.
    var selectedCenterID: String?

    /// Nordic Pulse's list of areas, for the picker. Loaded on demand and cached on disk.
    private(set) var directory: NordicPulseDirectory?
    private(set) var directoryError: String?
    private(set) var isLoadingDirectory = false

    @ObservationIgnored private var history: OpenHistory = {
        guard let data = UserDefaults.standard.data(forKey: Prefs.openHistory) else { return OpenHistory() }
        return (try? JSONDecoder().decode(OpenHistory.self, from: data)) ?? OpenHistory()
    }()

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?
    /// Snapshot stores (debug renders) leave the desktop widget alone.
    @ObservationIgnored private let publishesWidget: Bool

    init(startTimer: Bool = true) {
        publishesWidget = startTimer
        centers = Self.loadCenters()
        selectedCenterID = centers.first?.id
        directory = Self.loadCachedDirectory()
        if startTimer {
            // Picking a different menubar center changes what the small and medium widgets show.
            defaultsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.publishWidget() }
            }
            // One tick a minute checks both schedules, so changes in Settings apply without restarting anything.
            timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                Task { await self?.refreshIfDue() }
            }
            // Lets macOS group this wakeup with others, to save power.
            timer?.tolerance = 10
            // Catch up after the Mac wakes; the timer doesn't fire while asleep.
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { await self?.refreshIfDue() }
            }
        }
        Task { await refresh() }
    }

    private var groomingSchedule: GroomingSchedule {
        UserDefaults.standard.string(forKey: Prefs.groomingSchedule).flatMap(GroomingSchedule.init) ?? .default
    }

    private var weatherInterval: TimeInterval {
        TimeInterval((UserDefaults.standard.object(forKey: Prefs.weatherMinutes) as? Int ?? Prefs.defaultWeatherMinutes) * 60)
    }

    func refreshIfDue() async {
        if groomingSchedule.isDue(lastRefresh: lastGroomingRefresh), groomingRetryAfter <= .now {
            await refreshGrooming()
        }
        await refreshWeather(dueOnly: true)
        // The widget's heartbeat, so it can tell when the app has stopped updating it.
        publishWidget()
    }

    /// How long to wait after a refresh in which every report failed, e.g. before Wi-Fi reconnects on wake.
    private static let groomingRetryInterval: TimeInterval = 5 * 60

    /// Scheduled grooming refreshes hold off until this time, so being offline isn't retried every minute.
    @ObservationIgnored private var groomingRetryAfter = Date.distantPast

    /// Weather for centers other than the menubar one refreshes at most this often. Every copy of the app
    /// shares one WeatherKit quota (500k calls a month), and only the menubar center is on screen all day.
    static let otherCentersWeatherInterval: TimeInterval = 3 * 3600

    /// When each center's weather was last requested, successful or not, so a failing source isn't
    /// retried every minute. See `weatherRetryInterval`.
    @ObservationIgnored private var weatherRequested: [String: Date] = [:]

    /// Weather requests in a row that failed, by center.
    @ObservationIgnored private var weatherFailures: [String: Int] = [:]

    /// The wait after `failures` failed requests in a row: 5 minutes, doubling up to an hour, so weather comes
    /// back soon after a brief loss of network but an outage doesn't use up the WeatherKit quota.
    private static func weatherRetryInterval(failures: Int) -> TimeInterval {
        min(5 * 60 * pow(2, Double(failures - 1)), 3600)
    }

    private func isWeatherDue(_ center: Center) -> Bool {
        // Weather is stored with the report, so it waits for one.
        guard states[center.id]?.conditions != nil else { return false }
        let pinned = UserDefaults.standard.string(forKey: Prefs.menubarCenter) ?? Centers.defaultFeaturedID
        var interval = center.id == pinned ? weatherInterval : max(weatherInterval, Self.otherCentersWeatherInterval)
        if let failures = weatherFailures[center.id] { interval = min(interval, Self.weatherRetryInterval(failures: failures)) }
        // A small allowance so the schedule doesn't slip a minute on the minute tick.
        return (weatherRequested[center.id] ?? .distantPast) <= .now.addingTimeInterval(-interval + 30)
    }

    func conditions(for id: String) -> CenterConditions? { states[id]?.conditions }

    func center(id: String) -> Center? { centers.first { $0.id == id } }

    /// The center with this id, or the first one if it's no longer followed.
    func centerOrFirst(id: String) -> Center { center(id: id) ?? centers[0] }

    // MARK: - Choosing centers

    func isFollowing(_ center: Center) -> Bool { centers.contains { Self.sameSource($0, center) } }

    func follow(_ center: Center) {
        guard !isFollowing(center) else { return }
        setCenters(centers + [center])
        Task { await refresh(only: [center]) }
    }

    func unfollow(_ center: Center) {
        let remaining = centers.filter { !Self.sameSource($0, center) }
        guard !remaining.isEmpty else { return }
        setCenters(remaining)
    }

    private func setCenters(_ list: [Center]) {
        centers = list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let ids = Set(centers.map(\.id))
        states = states.filter { ids.contains($0.key) }
        history.keepOnly(ids)
        saveHistory()
        if let selected = selectedCenterID, !ids.contains(selected) { selectedCenterID = centers.first?.id }
        let defaults = UserDefaults.standard
        if !ids.contains(defaults.string(forKey: Prefs.menubarCenter) ?? Centers.defaultFeaturedID) {
            defaults.set(centers[0].id, forKey: Prefs.menubarCenter)
        }
        if let data = try? JSONEncoder().encode(centers) { defaults.set(data, forKey: Prefs.centers) }
        publishWidget()
    }

    /// Two centers are the same if they read the same source (ids of the original centers predate club ids).
    private static func sameSource(_ a: Center, _ b: Center) -> Bool { a.source == b.source }

    private static func loadCenters() -> [Center] {
        if let data = UserDefaults.standard.data(forKey: Prefs.centers),
           let saved = try? JSONDecoder().decode([Center].self, from: data), !saved.isEmpty {
            return saved
        }
        return Centers.starter.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Snapshots only: show a change without waiting a day for history.
    func setChangeForSnapshot(_ change: OpenChange, for id: String) { states[id]?.change = change }
    func setAlertsForSnapshot(_ alerts: [WeatherAlertInfo], for id: String) { states[id]?.conditions?.weather?.alerts = alerts }

    private func publishWidget() {
        guard publishesWidget else { return }
        WidgetBridge.publish(self)
        NotchbarBridge.publish(self)
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) { UserDefaults.standard.set(data, forKey: Prefs.openHistory) }
    }

    // MARK: - Nordic Pulse directory

    /// Fetches the directory unless a cached copy is less than a week old (or `force`).
    func loadDirectory(force: Bool = false) async {
        if !force, let directory, directory.fetchedAt > .now.addingTimeInterval(-7 * 86400) { return }
        guard !isLoadingDirectory else { return }
        isLoadingDirectory = true
        defer { isLoadingDirectory = false }
        do {
            let fresh = try await NordicPulseDirectory.fetch()
            directory = fresh
            directoryError = nil
            if let url = Self.directoryCacheURL, let data = try? JSONEncoder().encode(fresh) {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: url)
            }
        } catch {
            directoryError = error.localizedDescription
        }
    }

    private static var directoryCacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "\(Bundle.main.bundleIdentifier ?? "NordicConditions")/nordic-pulse-directory.json")
    }

    private static func loadCachedDirectory() -> NordicPulseDirectory? {
        guard let url = directoryCacheURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(NordicPulseDirectory.self, from: data)
    }

    // MARK: - Refreshing

    /// Everything: reports, then weather. The refresh button and launch.
    func refresh() async {
        await refreshGrooming()
        await refreshWeather()
    }

    /// Fetches just these centers, report and weather, e.g. ones the user just added.
    func refresh(only list: [Center]) async {
        await fetchReports(list)
        await fetchWeather(list)
        publishWidget()
    }

    func refreshGrooming() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        if await fetchReports(centers) {
            lastGroomingRefresh = .now
            groomingRetryAfter = .distantPast
        } else {
            // Nothing was read, so the refresh is still due; try again soon.
            groomingRetryAfter = .now.addingTimeInterval(Self.groomingRetryInterval)
        }
        publishWidget()
    }

    /// Weather for every center, or with `dueOnly` just the ones whose schedule has come round.
    func refreshWeather(dueOnly: Bool = false) async {
        guard !isRefreshingWeather else { return }
        let list = dueOnly ? centers.filter(isWeatherDue) : centers
        guard !list.isEmpty else { return }
        isRefreshingWeather = true
        defer { isRefreshingWeather = false }
        if await fetchWeather(list) { lastWeatherRefresh = .now }
        publishWidget()
        if weatherAttribution == nil,
           states.values.contains(where: { $0.conditions?.weather?.isWeatherKit == true }) {
            weatherAttribution = try? await WeatherKitSource.attribution()
        }
    }

    /// Returns whether weather arrived for at least one center.
    @discardableResult
    private func fetchWeather(_ list: [Center]) async -> Bool {
        // Weather is stored with a center's report and can use its coordinates, so skip centers without one.
        let targets = list.compactMap { center in states[center.id]?.conditions.map { (center, $0) } }
        for (center, _) in targets { weatherRequested[center.id] = .now }
        var anySucceeded = false
        await withTaskGroup(of: (String, Result<WeatherSummary, Error>).self) { group in
            for (center, conditions) in targets {
                group.addTask { (center.id, await ConditionsService.weather(for: center, conditions: conditions)) }
            }
            for await (id, result) in group {
                switch result {
                case .success:
                    anySucceeded = true
                    weatherFailures[id] = nil
                case .failure:
                    weatherFailures[id, default: 0] += 1
                }
                guard var conditions = states[id]?.conditions else { continue }
                // On failure this keeps the last good weather and notes the error.
                ConditionsService.apply(result, to: &conditions)
                states[id]?.conditions = conditions
            }
        }
        return anySucceeded
    }

    /// Returns whether at least one report was read.
    @discardableResult
    private func fetchReports(_ list: [Center]) async -> Bool {
        var anySucceeded = false
        await withTaskGroup(of: (String, Result<CenterConditions, Error>).self) { group in
            for center in list {
                group.addTask {
                    do { return (center.id, .success(try await ConditionsService.fetchReport(center))) }
                    catch { return (center.id, .failure(error)) }
                }
            }
            for await (id, result) in group {
                if case .success = result { anySucceeded = true }
                // Skip centers removed while their fetch was in flight.
                guard center(id: id) != nil else { continue }
                var state = states[id] ?? CenterState()
                switch result {
                case .success(var conditions):
                    // Reports and weather refresh on separate schedules; keep the weather we have.
                    conditions.weather = state.conditions?.weather
                    conditions.weatherError = state.conditions?.weatherError
                    state.conditions = conditions
                    state.error = nil
                    state.change = history.change(for: conditions)
                    history.record(conditions)
                case .failure(let error):
                    // Keep showing the last good data alongside the error.
                    state.error = error.localizedDescription
                }
                states[id] = state
            }
        }
        saveHistory()
        return anySucceeded
    }
}
