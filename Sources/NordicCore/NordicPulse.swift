import Foundation

/// Reads a Nordic Pulse ski-area page.
///
/// Nordic Pulse's JSON API (api.nordic-pulse.com) refuses requests that don't
/// come from its own site, but the public page is server-rendered and embeds the
/// same API responses in a `<script id="ng-state">` block (Angular transfer
/// state), keyed by request with `u` = API URL and `b` = response body. We read
/// that block instead of scraping the rendered HTML.
public enum NordicPulseParser {
    public static func parse(html: String, clubID: String, centerID: String) throws -> CenterConditions {
        guard let root = try transferState(in: html) else { throw SourceError.missing("Nordic Pulse data") }
        let entries = root.values.compactMap { $0 as? [String: Any] }

        func body(_ matches: (String) -> Bool) -> Any? {
            entries.first { ($0["u"] as? String).map(matches) ?? false }?["b"]
        }
        guard let area = body({ $0.contains("/ski-areas/\(clubID)?") }) as? [String: Any] else {
            throw SourceError.missing("the ski area record")
        }
        guard let data = body({ $0.contains("/ski-areas/\(clubID)/data") }) as? [String: Any],
              let rawTrails = data["trails"] as? [[String: Any]] else {
            throw SourceError.missing("the trail list")
        }

        var groupNames: [String: String] = [:]
        for group in area["groups"] as? [[String: Any]] ?? [] {
            if let id = group["groupId"] as? String, let name = group["groupName"] as? String {
                groupNames[id] = name
            }
        }

        // Trails are the segments an area lists. Routes are named groupings of segments: most areas'
        // routes overlap their trails (counting both would double the km), but some, like the
        // Mineral Belt Trail, hide every segment and list just the route. Use routes only then.
        let visible = rawTrails.filter { ($0["hide"] as? Bool) != true }
        let hasTrails = visible.contains { ($0["type"] as? String) == "trail" }
        let listed = visible.filter { ($0["type"] as? String) == (hasTrails ? "trail" : "route") }

        let trails: [Trail] = listed.compactMap { t in
            guard let name = t["name"] as? String else { return nil }
            let groupID = t["group"] as? String
            let groupName = groupID.flatMap { groupNames[$0] }
            let activities = t["activities"] as? [String] ?? []
            let lowerGroup = groupName?.lowercased() ?? ""

            // `activities` says what a trail is for. The `snowshoe` flag only means snowshoeing is
            // also allowed (the Mineral Belt Trail sets it on nearly every ski segment), so ignore it.
            let isSnowshoe = activities.isEmpty
                ? lowerGroup.contains("snowshoe")
                : activities.contains("snowshoe") && !activities.contains("nordic")
            let unmaintained = lowerGroup.contains("not groomed") || lowerGroup.contains("backcountry")

            let status: TrailStatus = switch t["open"] as? Bool {
            case true?: .open
            case false?: .closed
            case nil: .unknown
            }
            var note = localized(t["groomingNote"])
            if note?.isEmpty ?? true { note = t["groomingNotes"] as? String }

            return Trail(
                id: t["_id"] as? String ?? name,
                name: name,
                kind: isSnowshoe ? .snowshoe : .ski,
                group: groupName,
                difficulty: t["piste:difficulty"] as? String,
                status: status,
                distanceKm: number(t["distance"]).map { $0 / 1000 },
                lastGroomed: date(t["lastGroomed"]),
                lastTrackset: date(t["lastGroomedTrackSet"]),
                note: note.flatMap { $0.isEmpty ? nil : HTML.text($0) },
                countsTowardTotals: !unmaintained
            )
        }

        var conditions = CenterConditions(centerID: centerID, trails: trails)

        if let report = area["reportLatest"] as? [String: Any] {
            // French-language areas (Québec, France) may only write the report in French.
            if let content = localized(report["content"]) {
                conditions.summary = HTML.text(content)
            }
            conditions.summaryDate = date(report["updatedAt"])
        }

        // Snow fields are usually 0 or empty; treat only positive values as reported.
        // Nordic Pulse stores metric values (Colorado's region is set to °C), so cm.
        if let cm = number(area["snow24h"]), cm > 0 { conditions.reportedSnow24hIn = cm / 2.54 }
        if let cm = number(area["snowDepth"]), cm > 0 { conditions.reportedDepthIn = cm / 2.54 }

        if let coords = area["coordinates"] as? [Any], coords.count == 2,
           let lat = number(coords[0]), let lon = number(coords[1]) {
            conditions.coordinate = Coordinate(lat, lon)
        }
        return conditions
    }

    static func transferState(in html: String) throws -> [String: Any]? {
        guard let start = html.range(of: #"<script id="ng-state" type="application/json">"#),
              let end = html.range(of: "</script>", range: start.upperBound..<html.endIndex) else { return nil }
        let json = html[start.upperBound..<end.lowerBound]
        return try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    }

    /// English if it's there, else whichever language the area wrote in.
    static func localized(_ value: Any?) -> String? {
        guard let dict = value as? [String: Any] else { return nil }
        for key in ["en", "fr", "de"] {
            if let s = dict[key] as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return s }
        }
        return nil
    }

    static func number(_ value: Any?) -> Double? {
        switch value {
        case let n as NSNumber: n.doubleValue
        case let s as String: Double(s)
        default: nil
        }
    }

    static func date(_ value: Any?) -> Date? {
        guard let s = value as? String else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
