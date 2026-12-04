import AppKit
import NordicCore
import SwiftUI

@main
struct NordicConditionsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: ConditionsStore
    @State private var updater = Updater()

    init() {
        Migration.run()
        Migration.mergeOldHistory()
        DebugModes.runIfRequested()
        _store = State(initialValue: ConditionsStore())
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environment(store)
        } label: {
            MenuBarLabel()
                .environment(store)
        }
        .menuBarExtraStyle(.window)

        Window("Nordic Conditions", id: DetailView.windowID) {
            DetailView()
                .environment(store)
                .frame(minWidth: 880, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 760)
        .defaultLaunchBehavior(.suppressed)

        Settings {
            SettingsView()
                .environment(store)
                .environment(updater)
        }
        // Let the window be any height above the form's minimum, rather than pinned to one size.
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menubar-only: no Dock icon. (The bundled .app also sets LSUIElement.)
        NSApp.setActivationPolicy(.accessory)
        // macOS restores the Settings window's last saved size, which overrides SettingsView's ideal height.
        // Forget it at launch so Settings opens as tall as the screen allows.
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame com_apple_SwiftUI_Settings_window")
    }
}

/// What appears in the menubar: an icon plus the chosen stats for one center.
struct MenuBarLabel: View {
    /// The menubar draws its items in one colour and strips colour from text, so the amber warning
    /// sign has to be part of a non-template image. The skier is drawn white or black to match the
    /// menubar's appearance each time the image is drawn, as a template image would be.
    static let glyphWithAlert: NSImage = {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let skier = NSImage(systemSymbolName: GaugeStyle.glyph, accessibilityDescription: nil)!
            .withSymbolConfiguration(config)!
        let warning = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Weather alert")!
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
                .applying(.init(paletteColors: [.black, .systemOrange])))!
        let gap: CGFloat = 4
        let size = NSSize(width: skier.size.width + gap + warning.size.width, height: max(skier.size.height, warning.size.height))
        let image = NSImage(size: size, flipped: false) { _ in
            let tinted = NSImage(size: skier.size, flipped: false) { rect in
                skier.draw(in: rect)
                let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                (dark ? NSColor.white : NSColor.black).set()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: NSRect(x: 0, y: (size.height - skier.size.height) / 2, width: skier.size.width, height: skier.size.height))
            warning.draw(in: NSRect(x: skier.size.width + gap, y: (size.height - warning.size.height) / 2,
                                    width: warning.size.width, height: warning.size.height))
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "Nordic Conditions, weather alert"
        return image
    }()

    @Environment(ConditionsStore.self) private var store
    @AppStorage(Prefs.menubarCenter) private var centerID = Centers.all[0].id
    @AppStorage(Prefs.showOpen) private var showOpen = true
    @AppStorage(Prefs.showSnow) private var showSnow = true
    @AppStorage(Prefs.showName) private var showName = false
    @AppStorage(Prefs.showChange) private var showChange = true
    @AppStorage(Prefs.showAlerts) private var showAlerts = true
    @AppStorage(Prefs.showTemperature) private var showTemperature = true

    var body: some View {
        let center = store.centerOrFirst(id: centerID)
        let conditions = store.conditions(for: center.id)
        var parts: [String] = []
        if showName { parts.append(center.shortName) }
        if showOpen {
            // The menubar is monochrome, so the direction is a text arrow; the amount is in the dropdown.
            let arrow: String? = switch store.states[center.id]?.change?.direction {
            case .up?: "▲"
            case .down?: "▼"
            default: nil
            }
            let percent = Fmt.percent(conditions?.percentOpen)
            parts.append(showChange ? [arrow, percent].compactMap { $0 }.joined(separator: " ") : percent)
        }
        // ❄︎ (text style, since the menubar is monochrome) labels the snow figure, with a proper inch mark.
        if showSnow { parts.append("❄︎ " + Fmt.inches(conditions?.snow24hIn).replacingOccurrences(of: "\"", with: "″")) }
        if showTemperature { parts.append(Fmt.degrees(conditions?.weather?.temperatureF)) }
        // Warnings, watches and advisories at the menubar center: a warning sign up front.
        let alertMark = showAlerts && !(conditions?.weather?.alerts ?? []).isEmpty

        // MenuBarExtra renders an Image and a Text side by side; an image
        // interpolated inside the Text gets dropped.
        return HStack(spacing: 4) {
            if alertMark {
                Image(nsImage: Self.glyphWithAlert)
            } else {
                Image(systemName: GaugeStyle.glyph)
            }
            if !parts.isEmpty {
                // En spaces between the stats read cleaner than dot separators.
                Text(parts.joined(separator: "\u{2002}")).monospacedDigit()
            }
        }
    }
}
