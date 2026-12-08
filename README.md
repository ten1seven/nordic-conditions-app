# Nordic Conditions

A macOS menubar app showing nordic ski conditions. A new install starts with a few well-known centers (Methow Trails,
Royal Gorge, Soldier Hollow, Crested Butte Nordic, the American Birkebeiner Trail, Jackson Ski Touring Foundation,
Mt Van Hoevenberg and Canmore Nordic Centre) and opens **Add Centers** so you can pick your own from Nordic Pulse's
~425 areas; you can change them any time in **Settings → Centers**. Centers marked with a wrench (Breckenridge, Frisco)
are custom sources: scrapers written for those centers' own websites.

Installs from before 1.1 that never edited their list keep the original Colorado set (`Centers.colorado`).

- **Menubar:** an icon plus stats for one pinned center: % open terrain and snow in the last 24h (center name optional).
- **Popover:** every followed center at a glance, most km open first. The name at the top picks the menubar center; click a row for details.
- **Details window:** open terrain, snowfall, forecast, temperature, the latest groomer report, and every trail's status, length and last-groomed time.
- **Desktop widget:** small and medium show one center (medium adds the forecast); large lists every center. Right-click the desktop → **Edit Widgets** → search "Nordic". Right-click a placed widget → **Edit "Nordic Conditions"** to pick its center; left empty, it follows the menubar center.

Trail reports refresh at 8 AM and 2 PM, weather hourly, and both after waking from sleep and on demand.

## Reporting bugs

The ladybug button at the bottom of the popup opens a new GitHub issue with the app version, macOS version and each
followed center's data source and last error filled in. There are also bug and feature request forms under
[Issues](https://github.com/ten1seven/nordic-conditions-app/issues/new/choose).

## Download

**[ten1seven.github.io/nordic-conditions-app](https://ten1seven.github.io/nordic-conditions-app/)**, or grab
`NordicConditions.zip` from the [latest release](https://github.com/ten1seven/nordic-conditions-app/releases/latest).
Unzip and drag the app to Applications. It's signed and notarized, and updates itself (Sparkle).

## Build & run

Requires macOS 15+ and Xcode / Swift 6.

```bash
./scripts/build-app.sh            # builds build/Nordic Conditions.app
./scripts/build-app.sh --install  # also installs it to /Applications and launches it
open "build/Nordic Conditions.app"
```

"Launch at login" in the gear menu works from the bundled app.

Check the scrapers without the UI:

```bash
swift run nordic-check                        # fetch all centers live
swift run nordic-check --trails               # ...and list every trail
swift run nordic-check breckenridge page.html # parse a saved page
swift test
```

## Where the data comes from

None of these centers has a public API.

| Center | Source | How |
|---|---|---|
| Eldora, Snow Mountain Ranch, Devil's Thumb, Tennessee Pass, Boulder Nordic Club, Mineral Belt Trail | [Nordic Pulse](https://nordic-pulse.com) grooming pages | The page embeds Nordic Pulse's API responses as JSON (`<script id="ng-state">`). We read that. The API itself rejects requests from anywhere but their site. |
| Breckenridge Nordic | breckenridgenordic.com trail report | HTML scrape of the per-trail accordion |
| Frisco Nordic | townoffrisco.com trail conditions | HTML scrape of the trail table (no lengths, so % open is by trail count) |
| Snowfall & temperature | Open-Meteo, falling back to the National Weather Service | Modeled for each center's coordinates |

Notes:

- **% open** covers ski trails only (not snowshoe or unmaintained backcountry), weighted by length. "Partial" trails count as half.
- **Snow, last 24h** uses the center's own number if it reports one (Nordic Pulse has a field, rarely filled in). Otherwise it's modeled. Open-Meteo gives a true rolling 24h. NWS grid data only reaches back to early today, so the app labels that case "since 5:00 AM". Groomers' written reports (e.g. "3in on the snow board") show in the details window.
- The HTML scrapers will break if those sites are redesigned. The details window shows the error and keeps the last good data. Parsers are in `Sources/NordicCore/TownSites.swift`.

## Weather and WeatherKit

Weather comes from Apple Weather (WeatherKit), falling back to Open-Meteo and then the National Weather Service.
The menubar center's weather refreshes hourly by default and every other center's every 3 hours (Apple's forecasts
update about hourly, and every copy of the app shares the developer account's WeatherKit quota of 500k calls a
month); the refresh button updates everything. Trail reports refresh at 8 AM and 2 PM (both configurable in Settings).

WeatherKit is a restricted entitlement, so `scripts/build-app.sh` only enables it when
`Resources/embedded.provisionprofile` exists. That's a **Developer ID** provisioning profile (macOS) for the App ID
`com.jeremyfields.NordicConditions` with WeatherKit enabled on both its Capabilities and App Services tabs. The
script then signs with the matching Developer ID Application certificate. Without the profile it signs ad-hoc and
the app uses the fallbacks. Apple requires its Weather mark and a link to its data sources next to WeatherKit data;
the forecast sections show both.

## Desktop widget

`Sources/NordicWidget` is a WidgetKit extension built by SwiftPM like the app; `scripts/build-app.sh` packages it as
`Contents/PlugIns/NordicWidget.appex` (Info.plist from `Resources/Widget-Info.plist`) and signs it sandboxed. It does
no networking: after each refresh the app writes a formatted `WidgetSnapshot` (`Sources/NordicCore/WidgetSnapshot.swift`)
to the App Group `7G49Y875S8.com.jeremyfields.NordicConditions` and asks WidgetKit to reload. A Team-ID-prefixed group
needs no provisioning profile on macOS, but it does need a signed build, so ad-hoc builds leave the widget out.

Each widget's center is an App Intents setting (`Sources/NordicWidget/CenterIntent.swift`). WidgetKit only offers
it if the appex carries the `Metadata.appintents` bundle Xcode generates; SwiftPM doesn't, so
`scripts/widget-intents-metadata.sh` makes it with Xcode's `appintentsmetadataprocessor`. That needs Xcode
installed, not just the Command Line Tools.

macOS caches each widget's description (its name, sizes and settings) per build number. When testing a change to
those, install with a build number it hasn't seen, e.g. set `CFBundleVersion` to `6.1` in `Resources/Info.plist`
for the test build and revert it afterwards; otherwise the old description sticks.

The bundle id was `local.nordic-conditions` before WeatherKit; settings are copied over once on first launch.

## Releases and updates

The landing page is `docs/index.html`, served by GitHub Pages from `main`. Its download button always points at the
latest release's `NordicConditions.zip`. The app checks `docs/appcast.xml` once a day with
[Sparkle](https://sparkle-project.org); each entry carries an EdDSA signature made with a private key that stays in the
maintainer's keychain.

To cut a release, run the `/release` skill in Claude Code (`.claude/skills/release/SKILL.md`), or do its steps by hand:
`scripts/release.sh X.Y.Z` builds, signs, notarizes and Sparkle-signs the zip, then you add the appcast entry, tag,
and `gh release create`. `scripts/release.sh --dry-run` checks the build without notarizing or committing.

## App icon

Generated, like the other status apps' icons: `scripts/render-icon.swift` draws the 1024px artwork (dark tile, glacier-blue glow, the menubar's skier glyph and an open-terrain bar). After editing it, run `./scripts/make-icon.sh` to rebuild `Resources/AppIcon.icns`, then rebuild the app.

## Adding a center

Nordic Pulse areas need no code: pick them in Settings. The picker's list comes from Nordic Pulse's home page, which
embeds the whole directory (`/v3/ski-areas/static`) and region names (`/v3/regions`). It's cached for a week in
`~/Library/Caches/local.nordic-conditions/`. The followed list is saved in UserDefaults (`centers.v1`).
`nordic-check --directory [clubId]` lists the directory and optionally fetches one area.

A center that isn't on Nordic Pulse needs a parser (see `TownSites.swift`), a `DataSource` case, and an entry in
`Centers.all`. It then shows up under "Custom sources" in the picker.

Nordic Pulse quirks the parser handles:
- A trail's `activities` says whether it's a ski or snowshoe trail. The `snowshoe` flag only means snowshoeing is allowed too.
- Some areas, like the Mineral Belt Trail, hide every segment and list one "route" instead. Routes are used only when an area has no visible trails, since elsewhere they overlap the trails.
