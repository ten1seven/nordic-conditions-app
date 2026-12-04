import Foundation
import NordicCore

// Usage:
//   nordic-check                     fetch every center live and print a summary
//   nordic-check <center-id> <file>  parse a saved page for that center (no network)
//   nordic-check --directory [club]  list Nordic Pulse's areas; with a club id, fetch that area too
//   add --trails to list every trail

let args = CommandLine.arguments.dropFirst()
let showTrails = args.contains("--trails")
let positional = args.filter { !$0.hasPrefix("--") }

func pct(_ v: Double?) -> String { v.map { String(format: "%.0f%%", $0 * 100) } ?? "–" }
func num(_ v: Double?, _ f: String = "%.1f") -> String { v.map { String(format: f, $0) } ?? "–" }

func report(_ center: Center, _ c: CenterConditions) {
    print("== \(center.name)")
    print("   ski trails: \(c.skiTrails.count) (\(c.openSkiTrailCount) open/partial), snowshoe: \(c.snowshoeTrails.count), ignored: \(c.trails.filter { !$0.countsTowardTotals }.count)")
    print("   % open: \(pct(c.percentOpen))   km open: \(num(c.kmOpen)) / \(num(c.kmTotal))")
    print("   groomed last 24h: \(c.groomedCount(since: .now.addingTimeInterval(-86400)))   last groomed: \(c.lastGroomed.map { "\($0)" } ?? "–")")
    print("   reported snow 24h: \(num(c.reportedSnow24hIn))\"   modeled: \(num(c.weather?.snowPast24hIn))\"  next 24h: \(num(c.weather?.snowNext24hIn))\"  temp: \(num(c.weather?.temperatureF, "%.0f"))°F")
    if let e = c.weatherError { print("   weather error: \(e)") }
    if let w = c.weather {
        print("   weather source: \(w.source)")
        for a in w.alerts { print("   ALERT [\(a.severity)] \(a.title) · \(a.source) · ends \(a.ends.map { "\($0)" } ?? "?")") }
        if let now = w.current {
            print("   now: \(num(now.temperatureF, "%.0f"))°F \(now.condition) [\(now.symbol)] wind \(num(now.windMph, "%.0f")) gust \(num(now.gustMph, "%.0f")) mph, as of \(now.asOf)")
        }
        for d in w.daily {
            print("   \(d.date.formatted(.dateTime.weekday(.abbreviated).month().day())): \(num(d.highF, "%.0f"))/\(num(d.lowF, "%.0f"))°F snow \(num(d.snowIn))\" pop \(num(d.precipitationChance.map { $0 * 100 }, "%.0f"))% \(d.condition) [\(d.symbol)]")
        }
    }
    if let s = c.summary { print("   summary (\(c.summaryDate.map { "\($0)" } ?? "undated")): \(s.prefix(160).replacingOccurrences(of: "\n", with: " / "))") }
    if showTrails {
        for t in c.trails {
            print("     - [\(t.status.label)] \(t.name) · \(t.kind.rawValue) · \(t.difficulty ?? "-") · \(num(t.distanceKm, "%.2f"))km · groomed \(t.lastGroomed.map { "\($0)" } ?? "-")\(t.countsTowardTotals ? "" : " (not counted)")\(t.note.map { " · \($0)" } ?? "")")
        }
    }
}

if args.contains("--directory") {
    let directory = try await NordicPulseDirectory.fetch()
    print("\(directory.areas.count) areas in \(Set(directory.areas.map { "\($0.countryID)-\($0.regionID)" }).count) regions")
    for area in directory.areas where area.countryID == "US" && area.regionID == "CO" {
        print("   \(area.clubID)  \(area.name)  (\(area.city))  \(area.pageURL.absoluteString)")
    }
    if let clubID = positional.first {
        guard let area = directory.area(clubID: clubID) else { print("No area \(clubID)"); exit(1) }
        let center = Center(area: area)
        report(center, try await ConditionsService.fetch(center))
    }
    exit(0)
}

if positional.count == 2 {
    guard let center = Centers.center(id: positional[0]) else {
        print("Unknown center. Ids: \(Centers.all.map(\.id).joined(separator: ", "))")
        exit(1)
    }
    let html = try String(contentsOfFile: positional[1], encoding: .utf8)
    report(center, try ConditionsService.parse(html: html, for: center))
} else {
    await withTaskGroup(of: (Center, Result<CenterConditions, Error>).self) { group in
        for center in Centers.all {
            group.addTask {
                do { return (center, .success(try await ConditionsService.fetch(center))) } catch { return (center, .failure(error)) }
            }
        }
        for await (center, result) in group {
            switch result {
            case .success(let c): report(center, c)
            case .failure(let e): print("== \(center.name)\n   FAILED: \(e.localizedDescription)")
            }
        }
    }
}
