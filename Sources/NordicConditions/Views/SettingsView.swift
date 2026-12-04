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
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                centersSection
                menuBarSection
                refreshSection
                if updater.isAvailable { updatesSection }
                aboutSection
            }
            .padding(22)
        }
        .scrollIndicators(.automatic)
        .background(CardBackground(accent: GaugeStyle.brand, glowRadius: 420, glowOpacity: 0.16))
        .tint(GaugeStyle.brand)
        .preferredColorScheme(.dark)
        // The content scrolls once its height is limited, so following many centers can't outgrow the
        // screen. Drag the window taller to see more.
        .frame(width: 460)
        .frame(minHeight: 360, idealHeight: Self.idealHeight, maxHeight: .infinity)
        // SwiftUI opens the Settings window at its own height whatever the ideal says, so size it directly.
        .background(SettingsWindowSizer(width: 460, height: Self.idealHeight))
        .sheet(isPresented: $showingPicker) { CenterPicker().environment(store) }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    // MARK: - Sections

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: GaugeStyle.glyph)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [GaugeStyle.brand, GaugeStyle.brand.opacity(0.55)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)))
            VStack(alignment: .leading, spacing: 2) {
                Text("Nordic Conditions")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(CardTheme.primary)
                Text("Version \(version)")
                    .font(.system(size: 12)).foregroundStyle(CardTheme.secondary)
            }
        }
    }

    private var centersSection: some View {
        SettingsSection("Centers", note: Text("\(Image(systemName: CustomSourceBadge.symbol)) Custom source: read from the center's own website, not Nordic Pulse. \(Image(systemName: "pin.fill")) Shown in the menu bar.")) {
            ForEach(store.centers) { center in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(center.name).font(.system(size: 13, weight: .medium)).foregroundStyle(CardTheme.primary)
                            if center.isCustom { CustomSourceBadge(size: 9) }
                            if center.id == centerID {
                                Image(systemName: "pin.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(GaugeStyle.brand)
                            }
                        }
                        Text(center.location).font(.system(size: 11)).foregroundStyle(CardTheme.tertiary)
                    }
                    .lineLimit(1)
                    Spacer()
                    RemoveButton(disabled: store.centers.count == 1, name: center.name) { store.unfollow(center) }
                }
                .settingsRow()
            }
            Button { showingPicker = true } label: {
                Label("Add Centers…", systemImage: "plus.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(GaugeStyle.brand)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .settingsRow(last: true)
        }
    }

    private var menuBarSection: some View {
        SettingsSection("Menu bar", note: Text("You can also pick the center from the name at the top of the dropdown.")) {
            // A live preview of the menubar item with the current choices.
            HStack {
                Spacer()
                MenuBarLabel()
                    .environment(store)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.14)))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(red: 0.13, green: 0.16, blue: 0.22))
            .overlay(alignment: .bottom) { Rectangle().fill(CardTheme.hairline).frame(height: 1) }

            SettingsRow("Center") {
                Picker("Center", selection: $centerID) {
                    ForEach(store.centers) { Text($0.name).tag($0.id) }
                }
            }
            SettingsToggle("Center name", isOn: $showName)
            SettingsToggle("% open terrain", isOn: $showOpen)
            SettingsToggle("▲▼ change since yesterday", isOn: $showChange).disabled(!showOpen).opacity(showOpen ? 1 : 0.5)
            SettingsToggle("Snow in the last 24 hours", isOn: $showSnow)
            SettingsToggle("Current temperature", isOn: $showTemperature)
            SettingsToggle("Weather alert sign", isOn: $showAlerts, last: true)
        }
    }

    private var refreshSection: some View {
        SettingsSection("Refresh", note: Text("Weather updates on this schedule for the menu bar center; other centers update every 3 hours. The refresh button updates everything.")) {
            SettingsRow("Trail reports") {
                Picker("Trail reports", selection: $groomingSchedule) {
                    ForEach(GroomingSchedule.allCases) { Text($0.label).tag($0) }
                }
            }
            SettingsRow("Weather") {
                Picker("Weather", selection: $weatherMinutes) {
                    Text("Every 15 minutes").tag(15)
                    Text("Every 30 minutes").tag(30)
                    Text("Every hour").tag(60)
                    Text("Every 2 hours").tag(120)
                }
            }
            SettingsToggle("Launch at login", isOn: $launchAtLogin, last: loginError == nil)
                .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
            if let loginError {
                Text(loginError).font(.system(size: 11)).foregroundStyle(CardTheme.danger).settingsRow(last: true)
            }
        }
    }

    private var updatesSection: some View {
        SettingsSection("Updates") {
            if let available = updater.availableVersion {
                SettingsRow("Version \(available) is available") {
                    Button("Install…") { updater.installAvailableUpdate() }
                }
            }
            SettingsToggle("Check for updates automatically", isOn: Binding(
                get: { updater.automaticallyChecks },
                set: { updater.automaticallyChecks = $0 }
            ))
            SettingsRow("Version \(version)", last: true) {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
        }
    }

    private var aboutSection: some View {
        SettingsSection("About the data") {
            Text("Most centers report through Nordic Pulse; Breckenridge and Frisco are read from their own trail pages. Weather comes from Apple Weather, or from Open-Meteo or the National Weather Service when Apple Weather can't be reached (NWS covers the US only, and its snow figure only goes back to early today).")
                .font(.system(size: 12)).foregroundStyle(CardTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .settingsRow()
            HStack(spacing: 16) {
                Button { BugReport.open(store: store, featuredID: centerID) } label: {
                    Label("Report a Bug", systemImage: "ladybug")
                }
                Link(destination: URL(string: "https://ten1seven.github.io/nordic-conditions-app/")!) {
                    Label("Website", systemImage: "safari")
                }
                Spacer()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(GaugeStyle.brand)
            .settingsRow(last: true)
        }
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

// MARK: - Building blocks

/// A titled card of rows, like the dropdown's panels.
private struct SettingsSection<Content: View>: View {
    let title: String
    var note: Text?
    @ViewBuilder var content: Content

    init(_ title: String, note: Text? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            CardLabel(title)
            VStack(spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CardTheme.panelFill))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CardTheme.panelStroke))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            if let note {
                note.font(.system(size: 11)).foregroundStyle(CardTheme.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private extension View {
    /// Row padding and a hairline divider underneath (except on the last row).
    func settingsRow(last: Bool = false) -> some View {
        self
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                if !last { Rectangle().fill(CardTheme.hairline).frame(height: 1).padding(.leading, 12) }
            }
    }
}

/// A label on the left and a control on the right.
private struct SettingsRow<Control: View>: View {
    let title: String
    var last = false
    @ViewBuilder var control: Control

    init(_ title: String, last: Bool = false, @ViewBuilder control: () -> Control) {
        self.title = title
        self.last = last
        self.control = control()
    }

    var body: some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(CardTheme.primary)
            Spacer(minLength: 12)
            control.labelsHidden().fixedSize().controlSize(.small)
        }
        .settingsRow(last: last)
    }
}

private struct SettingsToggle: View {
    let title: String
    @Binding var isOn: Bool
    var last = false

    init(_ title: String, isOn: Binding<Bool>, last: Bool = false) {
        self.title = title
        self._isOn = isOn
        self.last = last
    }

    var body: some View {
        SettingsRow(title, last: last) {
            Toggle(title, isOn: $isOn).toggleStyle(.switch)
        }
    }
}

private struct RemoveButton: View {
    let disabled: Bool
    let name: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(hovering ? CardTheme.primary : CardTheme.secondary)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.18 : 0.08)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .help(disabled ? "Keep at least one center" : "Remove \(name)")
        .accessibilityLabel("Remove \(name)")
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
