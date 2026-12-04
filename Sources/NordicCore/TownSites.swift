import Foundation

/// breckenridgenordic.com/trail-reports-in-breckenridge/
///
/// A WordPress page with one "trail-report" section per trail type
/// ("Ski Trail Report", "Snowshoe Trail Report"). Each trail is an accordion
/// button whose title reads "Name – Status", followed by a panel listing
/// status, snow type, distance and a note, each tagged by an SVG icon class.
public enum BreckenridgeParser {
    public static func parse(html: String, centerID: String) throws -> CenterConditions {
        // Map each trail-report section ("component-4") to its heading.
        var sectionHeadings: [String: String] = [:]
        let sections = html.components(separatedBy: #"data-component="trail-report""#)
        for (i, section) in sections.enumerated().dropFirst() {
            // The section's id attribute sits just before the split point.
            if let id = HTML.firstMatch(#"id="component-(\d+)"\s*$"#, in: String(sections[i - 1].suffix(200)))?.first {
                sectionHeadings[id] = HTML.firstMatch(#"<h2[^>]*>(.*?)</h2>"#, in: section).map { HTML.text($0[0]) } ?? ""
            }
        }

        var trails: [Trail] = []
        for chunk in html.components(separatedBy: #"<button class="trail-toggle"#).dropFirst() {
            guard let target = HTML.firstMatch(##"data-toggle-target="#mobile-trail-component-(\d+)-(\d+)"##, in: chunk),
                  let rawTitle = HTML.firstMatch(#"class="[^"]*trail-title[^"]*">(.*?)</p>"#, in: chunk)?.first else { continue }

            let title = HTML.text(rawTitle)
            // "Baby Doe – Open" → name "Baby Doe"
            var name = title.components(separatedBy: " \u{2013} ").first ?? title
            // Some titles also carry a status in the name itself ("Friend's Trail- Closed").
            name = name.replacingOccurrences(
                of: #"\s*[-\x{2013}]\s*(open|closed|partial[\w\s]*)\s*$"#, with: "",
                options: [.regularExpression, .caseInsensitive]
            ).trimmingCharacters(in: .whitespaces)

            let heading = sectionHeadings[target[0]] ?? ""
            let difficulty = HTML.firstMatch(#"<svg class="icon icon-([A-Za-z-]+) flex-initial"#, in: chunk)?.first
            let statusClass = HTML.firstMatch(#"icon-trail-(Open|Partial-Open|Closed)"#, in: chunk)?.first?.lowercased()
            let status: TrailStatus = switch statusClass {
            case "open": .open
            case "partial-open": .partial
            case "closed": .closed
            default: statusFromText(title)
            }
            let distance = HTML.firstMatch(#"icon-distance"></use></svg>(.*?)</li>"#, in: chunk).flatMap { HTML.kilometres(HTML.text($0[0])) }
            let snowType = HTML.firstMatch(#"icon-snow-type"></use></svg>(.*?)</li>"#, in: chunk).map { HTML.text($0[0]) }
            let note = HTML.firstMatch(#"icon-trail-note"></use></svg>(.*?)</li>"#, in: chunk)
                .map { HTML.text($0[0]).replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression) }
                .flatMap { ["na", "n/a", "none", ""].contains($0.lowercased()) ? nil : $0 }
            let combinedNote = [snowType, note].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")

            trails.append(Trail(
                id: "breck-\(target[0])-\(target[1])",
                name: name,
                kind: heading.lowercased().contains("snowshoe") ? .snowshoe : .ski,
                group: heading.isEmpty ? nil : heading,
                difficulty: difficulty,
                status: status,
                distanceKm: distance,
                note: combinedNote.isEmpty ? nil : combinedNote
            ))
        }
        guard !trails.isEmpty else { throw SourceError.missing("the trail report") }

        var conditions = CenterConditions(centerID: centerID, trails: trails)
        if let summary = HTML.firstMatch(#"Trail Report[^<]*</h3>\s*<p[^>]*>(.*?)</p>"#, in: html)?.first {
            conditions.summary = HTML.text(summary)
        }
        return conditions
    }

    static func statusFromText(_ text: String) -> TrailStatus {
        let t = text.lowercased()
        if t.contains("partial") { return .partial }
        if t.contains("closed") { return .closed }
        if t.contains("open") { return .open }
        return .unknown
    }
}

/// townoffrisco.com/things-to-do/frisco-nordic-center/trail-conditions/
///
/// A plain table: Trail | Difficulty Level | Open/Closed | Notes. Snowshoe
/// trails are rows whose difficulty is "Snowshoe". No lengths are given, so
/// % open is by trail count.
public enum FriscoParser {
    public static func parse(html: String, centerID: String) throws -> CenterConditions {
        guard let tableStart = html.range(of: "<table"),
              let tableEnd = html.range(of: "</table>", range: tableStart.upperBound..<html.endIndex) else {
            throw SourceError.missing("the trail table")
        }
        let table = String(html[tableStart.lowerBound..<tableEnd.upperBound])

        var trails: [Trail] = []
        for row in HTML.matches(#"<tr[^>]*>(.*?)</tr>"#, in: table) {
            let cells = HTML.matches(#"<td[^>]*>(.*?)</td>"#, in: row[0]).map { HTML.text($0[0]) }
            guard cells.count >= 3, !cells[0].isEmpty else { continue }
            let difficulty = cells[1]
            let isSnowshoe = difficulty.lowercased().contains("snowshoe")
            let note = cells.count > 3 && !cells[3].isEmpty ? cells[3] : nil
            trails.append(Trail(
                id: "frisco-\(trails.count)",
                name: cells[0],
                kind: isSnowshoe ? .snowshoe : .ski,
                difficulty: isSnowshoe ? nil : difficulty,
                status: BreckenridgeParser.statusFromText(cells[2]),
                note: note
            ))
        }
        guard !trails.isEmpty else { throw SourceError.missing("any trails in the table") }

        var conditions = CenterConditions(centerID: centerID, trails: trails)
        // The status message is the first paragraph after the page heading.
        if let h1 = html.range(of: "<h1"),
           let p = HTML.firstMatch(#"<p[^>]*>(.*?)</p>"#, in: String(html[h1.upperBound...].prefix(5000)))?.first {
            let text = HTML.text(p)
            if !text.isEmpty { conditions.summary = text }
        }
        return conditions
    }
}
