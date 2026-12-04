import NordicCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(ConditionsStore.self) private var store
    @Environment(Updater.self) private var updater
    @AppStorage(Prefs.menubarCenter) private var centerID = Centers.defaultFeaturedID
    @AppStorage(Prefs.showName) private var showName = false
    @AppStorage(Prefs.showOpen) private var showOpen = true
    @AppStorage(Prefs.showSnow) private var showSnow = true
    @AppStorage(Prefs.showChange) private var showChange = true
    @AppStorage(Prefs.showAlerts) private var showAlerts = true
    @AppStorage(Prefs.showTemperature) private var showTemperature = true
    @AppStorage(Prefs.groomingSchedule) private var groomingSchedule = GroomingSchedule.default
    @AppStorage(Prefs.weatherMinutes) private var weatherMinutes = Prefs.defaultWeatherMinutes
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var showingPicker = false

    var body: some View {
        Form {
            Section {
                ForEach(store.centers) { center in
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Text(center.name)
                            if center.isCustom { CustomSourceBadge(size: 10, style: AnyShapeStyle(.secondary)) }
                            Text(center.location).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer()
                        Button { store.unfollow(center) } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .disabled(store.centers.count == 1)
                        .help(store.centers.count == 1 ? "Keep at least one center" : "Remove \(center.name)")
                        .accessibilityLabel("Remove \(center.name)")
                    }
                }
                Button("Add Centers…") { showingPicker = true }
            } header: {
                Text("Centers")
            } footer: {
                Label(CustomSourceBadge.help, systemImage: CustomSourceBadge.symbol)
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Menu bar") {
                Picker("Center", selection: $centerID) {
                    ForEach(store.centers) { Text($0.name).tag($0.id) }
                }
                Toggle("Show center name", isOn: $showName)
                Toggle("Show % open terrain", isOn: $showOpen)
                Toggle("Show ▲▼ change since yesterday", isOn: $showChange)
                    .disabled(!showOpen)
                Toggle("Show snow in the last 24 hours", isOn: $showSnow)
                Toggle("Show current temperature", isOn: $showTemperature)
                Toggle("Show ⚠︎ when there's a weather alert", isOn: $showAlerts)
                Text("You can also pick the center from the name at the top of the dropdown.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Behavior") {
                Picker("Check trail reports", selection: $groomingSchedule) {
                    ForEach(GroomingSchedule.allCases) { Text($0.label).tag($0) }
                }
                Picker("Update weather every", selection: $weatherMinutes) {
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                    Text("2 hours").tag(120)
                }
                Text("For the menu bar center. Other centers update every 3 hours, or whenever you click refresh.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }

            if updater.isAvailable {
                Section("Updates") {
                    Toggle("Check for updates automatically", isOn: Binding(
                        get: { updater.automaticallyChecks },
                        set: { updater.automaticallyChecks = $0 }
                    ))
                    HStack {
                        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Check for Updates…") { updater.checkForUpdates() }
                            .disabled(!updater.canCheckForUpdates)
                    }
                }
            }

            Section("Data") {
                Text("Most centers report through Nordic Pulse. Breckenridge and Frisco are read from their own trail pages. Weather comes from Apple Weather, or from Open-Meteo or the National Weather Service when Apple Weather can't be reached (NWS data only goes back to early today, so its figure is snow since then, and it covers the US only). The refresh button updates both reports and weather.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        // A grouped Form scrolls on its own once its height is limited. It used to size itself to its
        // content, which outgrew the screen once you follow many centers. Drag the window taller to see more.
        .frame(width: 460)
        .frame(minHeight: 360, idealHeight: Self.idealHeight, maxHeight: .infinity)
        // SwiftUI opens the Settings window at its own height whatever the ideal says, so size it directly.
        .background(SettingsWindowSizer(width: 460, height: Self.idealHeight))
        .sheet(isPresented: $showingPicker) { CenterPicker().environment(store) }
    }

    /// As tall as the screen allows (less the title bar and a small margin), up to the full form.
    private static var idealHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return min(1100, max(360, screen - 60))
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn't change the login item: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

/// When the Settings window opens, makes it `width` wide (fixed) and as tall as `height`, keeping it on screen.
/// Its height stays resizable.
private struct SettingsWindowSizer: NSViewRepresentable {
    let width: CGFloat
    let height: CGFloat

    func makeNSView(context: Context) -> NSView { SizingView(width: width, height: height) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class SizingView: NSView {
        let width: CGFloat
        let height: CGFloat
        init(width: CGFloat, height: CGFloat) {
            self.width = width
            self.height = height
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Wait a turn: SwiftUI sets its own frame after adding the view.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.styleMask.insert(.resizable)
                window.contentMinSize = NSSize(width: self.width, height: 360)
                window.contentMaxSize = NSSize(width: self.width, height: .greatestFiniteMagnitude)
                let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
                let wanted = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: self.width, height: self.height))
                var frame = window.frame
                let targetHeight = min(max(frame.height, wanted.height), visible.height)
                frame.origin.x = frame.midX - wanted.width / 2
                frame.size.width = wanted.width
                frame.origin.y = max(visible.minY, min(frame.midY - targetHeight / 2, visible.maxY - targetHeight))
                frame.size.height = targetHeight
                window.setFrame(frame, display: true, animate: false)
            }
        }
    }
}
