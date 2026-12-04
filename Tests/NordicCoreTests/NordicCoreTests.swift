import Foundation
import Testing
@testable import NordicCore

@Test func weatherSumsSnowInTheRightWindows() throws {
    // Open-Meteo hourly format; each value is the total for the hour ending at `time`.
    let json = """
    {"hourly":{
      "time":["2026-12-02T10:00","2026-12-02T13:00","2026-12-03T06:00","2026-12-03T12:00","2026-12-03T13:00","2026-12-04T12:00","2026-12-04T13:00"],
      "snowfall":[5.0, 0.4, 1.1, 0.5, 0.2, 0.3, 9.0],
      "temperature_2m":[10, 11, 12, 18.6, 20, 15, 14]
    }}
    """
    let response = try JSONDecoder().decode(OpenMeteo.Response.self, from: Data(json.utf8))
    let now = ISO8601DateFormatter().date(from: "2026-12-03T12:10:00Z")!
    let summary = try OpenMeteo.summarize(response, now: now)

    // Past 24h: 13:00 yesterday through 12:00 today. 10:00 yesterday is too old.
    #expect(abs(summary.snowPast24hIn - 2.0) < 0.0001)
    // Next 24h: 13:00 today through 12:00 tomorrow. 13:00 tomorrow is too far out.
    #expect(abs(summary.snowNext24hIn - 0.5) < 0.0001)
    #expect(summary.temperatureF == 18.6)
    #expect(summary.source == "Open-Meteo")
}

@Test func nwsProratesBlocksAndStopsAtGridStart() throws {
    // Shape of api.weather.gov gridpoint data (mm, degC).
    let json = """
    {"properties":{
      "snowfallAmount":{"uom":"wmoUnit:mm","values":[
        {"validTime":"2026-12-03T12:00:00+00:00/PT6H","value":76.2},
        {"validTime":"2026-12-03T18:00:00+00:00/PT6H","value":25.4},
        {"validTime":"2026-12-04T00:00:00+00:00/P1D","value":50.8}]},
      "temperature":{"uom":"wmoUnit:degC","values":[
        {"validTime":"2026-12-03T12:00:00+00:00/PT2H","value":-5},
        {"validTime":"2026-12-03T14:00:00+00:00/PT1H","value":0}]}
    }}
    """
    let grid = try JSONDecoder().decode(NWS.Grid.self, from: Data(json.utf8))
    let now = ISO8601DateFormatter().date(from: "2026-12-03T14:30:00Z")!
    let s = NWS.summarize(grid, now: now)

    // Past: 2.5 of the first 6h block's 3" → 1.25". Window starts at the grid start, not 24h back.
    #expect(abs(s.snowPast24hIn - 1.25) < 0.0001)
    #expect(s.pastWindowStart == ISO8601DateFormatter().date(from: "2026-12-03T12:00:00Z")!)
    // Next 24h (to 14:30 tomorrow): 1.75" + 1" + 14.5/24 of 2".
    #expect(abs(s.snowNext24hIn - (1.75 + 1 + 2 * 14.5 / 24)) < 0.0001)
    #expect(s.temperatureF == 32)
    #expect(NWS.duration("P7DT13H") == TimeInterval(7 * 86400 + 13 * 3600))
    #expect(NWS.duration("PT6H") == 21600)
}

@Test func decodesEntitiesAndStripsTags() {
    #expect(HTML.text("<p>Baby Doe &#8211; Open</p><p>Kim&rsquo;s &amp; M&#x2019;Rezy</p>") == "Baby Doe \u{2013} Open\nKim\u{2019}s & M\u{2019}Rezy")
    #expect(HTML.kilometres(".2km") == 0.2)
    #expect(HTML.kilometres("1.5 Km") == 1.5)
}

@Test func percentOpenWeightsByLengthAndCountsPartialAsHalf() {
    var c = CenterConditions(centerID: "x", trails: [
        Trail(id: "a", name: "A", kind: .ski, status: .open, distanceKm: 3),
        Trail(id: "b", name: "B", kind: .ski, status: .partial, distanceKm: 2),
        Trail(id: "c", name: "C", kind: .ski, status: .closed, distanceKm: 5),
        Trail(id: "s", name: "S", kind: .snowshoe, status: .open, distanceKm: 50),
        Trail(id: "bc", name: "BC", kind: .ski, status: .closed, distanceKm: 50, countsTowardTotals: false),
    ])
    #expect(abs(c.percentOpen! - 0.4) < 0.0001) // (3 + 1) / 10

    // Without lengths it falls back to trail count.
    c.trails = [
        Trail(id: "a", name: "A", kind: .ski, status: .open),
        Trail(id: "b", name: "B", kind: .ski, status: .closed),
    ]
    #expect(c.percentOpen == 0.5)
}

@Test func parsesTheNordicPulseDirectory() throws {
    let state: [String: Any] = [
        "a": ["u": "https://api.nordic-pulse.com/v3/regions?project=npw", "b": [
            ["regionId": "CO", "countryId": "US", "name": ["en": "Colorado", "fr": "Colorado"]],
            ["regionId": "QC", "countryId": "CA", "name": ["en": "Quebec", "fr": "Québec"]],
        ]],
        "b": ["u": "https://api.nordic-pulse.com/v3/ski-areas/static?project=npw", "b": [
            ["clubId": "US-CO-GrandLakeNordicCenter", "countryId": "US", "regionId": "CO",
             "permalink": "Grand-Lake-Nordic-Center", "name": ["en": "Grand Lake Nordic Center"],
             "city": ["en": "Grand Lake"], "coordinates": [40.24, -105.82], "active": true],
            ["clubId": "QC-Nakkertok", "countryId": "CA", "regionId": "QC", "permalink": "Nakkertok",
             "name": ["en": "", "fr": "Nakkertok Nordique"], "city": ["fr": "Cantley"], "active": true, "hidden": false],
            ["clubId": "US-CO-Hidden", "countryId": "US", "regionId": "CO", "permalink": "x",
             "name": ["en": "Hidden"], "active": true, "hidden": true],
            ["clubId": "US-CO-Inactive", "countryId": "US", "regionId": "CO", "permalink": "y",
             "name": ["en": "Inactive"], "active": false],
        ]],
    ]
    let json = String(decoding: try JSONSerialization.data(withJSONObject: state), as: UTF8.self)
    let html = #"<html><script id="ng-state" type="application/json">"# + json + "</script></html>"
    let directory = try NordicPulseDirectory.parse(html: html)

    #expect(directory.areas.map(\.clubID).sorted() == ["QC-Nakkertok", "US-CO-GrandLakeNordicCenter"])
    let grandLake = try #require(directory.area(clubID: "US-CO-GrandLakeNordicCenter"))
    #expect(directory.regionName(for: grandLake) == "Colorado")
    #expect(grandLake.pageURL.absoluteString == "https://nordic-pulse.com/ski-areas/US/CO/Grand-Lake-Nordic-Center")

    let center = Center(area: grandLake)
    #expect(center.id == "US-CO-GrandLakeNordicCenter")
    #expect(center.shortName == "Grand Lake")
    #expect(center.location == "Grand Lake, CO")
    #expect(center.source == .nordicPulse(clubID: "US-CO-GrandLakeNordicCenter"))
    #expect(!center.isCustom)

    // Falls back to French when there's no English name.
    #expect(directory.area(clubID: "QC-Nakkertok")?.name == "Nakkertok Nordique")
}

@Test func centersRoundTripThroughJSON() throws {
    let data = try JSONEncoder().encode(Centers.all)
    #expect(try JSONDecoder().decode([Center].self, from: data) == Centers.all)
    #expect(Centers.custom.map(\.id).sorted() == ["breckenridge", "frisco"])
}

@Test func starterCentersAreNordicPulseAreas() {
    // Built like centers picked in Settings: id is the club id, so following/unfollowing matches.
    for center in Centers.starter {
        #expect(center.id == center.nordicPulseClubID)
        #expect(center.reportURL.absoluteString.hasPrefix("https://nordic-pulse.com/ski-areas/"))
    }
    #expect(Set(Centers.starter.map(\.id)).count == Centers.starter.count)
    #expect(Centers.defaultFeaturedID == "US-WA-MethowTrails")
    #expect(Centers.center(id: "US-NY-MtVanHoevenberg")?.location == "Lake Placid, NY")
}

@Test func openHistoryComparesWithTheLastEarlierDay() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Denver")!
    func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }
    func conditions(_ id: String, openKm: Double, totalKm: Double = 10) -> CenterConditions {
        CenterConditions(centerID: id, trails: [
            Trail(id: "o", name: "O", kind: .ski, status: .open, distanceKm: openKm),
            Trail(id: "c", name: "C", kind: .ski, status: .closed, distanceKm: totalKm - openKm),
        ])
    }

    var history = OpenHistory()
    #expect(history.change(for: conditions("a", openKm: 2), at: at(2, 9), calendar: calendar) == nil)

    history.record(conditions("a", openKm: 1), at: at(2, 8), calendar: calendar)
    history.record(conditions("a", openKm: 2), at: at(2, 20), calendar: calendar) // last reading of the day wins
    // Same day, nothing earlier on record: compare with the day's first reading (8 AM, 1 km).
    let sameDay = history.change(for: conditions("a", openKm: 0), at: at(2, 21), calendar: calendar)
    #expect(sameDay?.direction == .down)
    #expect(abs((sameDay?.amount ?? 0) + 1) < 0.0001)
    #expect(sameDay?.since == at(2, 8))
    #expect(sameDay?.sinceIsDay == false)

    let up = history.change(for: conditions("a", openKm: 3.5), at: at(3, 9), calendar: calendar)
    #expect(up?.unit == .km)
    #expect(abs((up?.amount ?? 0) - 1.5) < 0.0001)
    #expect(up?.direction == .up)
    #expect(history.change(for: conditions("a", openKm: 2.02), at: at(3, 9), calendar: calendar)?.direction == .same)
    #expect(history.change(for: conditions("a", openKm: 0), at: at(3, 9), calendar: calendar)?.direction == .down)

    // Today's own reading isn't used as "yesterday"; a gap compares with the latest earlier day.
    history.record(conditions("a", openKm: 5), at: at(5, 7), calendar: calendar)
    let gap = history.change(for: conditions("a", openKm: 5), at: at(5, 9), calendar: calendar)
    #expect(abs((gap?.amount ?? 0) - 3) < 0.0001)
    #expect(gap?.since == calendar.startOfDay(for: at(2, 0)))

    // Centers without trail lengths compare % open in points.
    let noLengths = { (open: Bool) in
        CenterConditions(centerID: "f", trails: [
            Trail(id: "1", name: "1", kind: .ski, status: open ? .open : .closed),
            Trail(id: "2", name: "2", kind: .ski, status: .closed),
        ])
    }
    history.record(noLengths(false), at: at(2, 12), calendar: calendar)
    let points = history.change(for: noLengths(true), at: at(3, 12), calendar: calendar)
    #expect(points?.unit == .percentPoints)
    #expect(points?.amount == 50)

    history.keepOnly(["a"])
    #expect(history.days.keys.sorted() == ["a"])
}

@Test func adoptsReadingsFromAnEarlierHistoryAsFirstOfDay() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Denver")!
    let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 9))!
    let evening = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 17))!
    func eldora(_ km: Double) -> CenterConditions {
        CenterConditions(centerID: "eldora", trails: [
            Trail(id: "o", name: "O", kind: .ski, status: km > 0 ? .open : .closed, distanceKm: max(km, 0.001)),
            Trail(id: "c", name: "C", kind: .ski, status: .closed, distanceKm: 18),
        ])
    }
    var old = OpenHistory()
    old.record(eldora(1.9), at: morning, calendar: calendar)
    var current = OpenHistory()
    current.record(eldora(0), at: evening, calendar: calendar)

    current.adoptFirstReadings(from: old)
    let change = current.change(for: eldora(0), at: evening, calendar: calendar)
    #expect(change?.direction == .down)
    #expect(abs((change?.amount ?? 0) + 1.9) < 0.01)
}

@Test func parsesNWSAlertsMostSevereFirst() throws {
    let json = """
    {"features":[
      {"properties":{"event":"Winter Weather Advisory","severity":"Moderate","senderName":"NWS Boulder CO",
        "areaDesc":"Front Range Foothills","ends":"2026-12-06T00:00:00-07:00","id":"https://api.weather.gov/alerts/a"}},
      {"properties":{"event":"Winter Storm Warning","severity":"Severe","senderName":"NWS Boulder CO",
        "areaDesc":"Front Range Foothills","ends":null,"expires":"2026-12-06T05:00:00-07:00","id":"https://api.weather.gov/alerts/b"}},
      {"properties":{"event":"Winter Storm Warning","severity":"Severe","senderName":"NWS Boulder CO","id":"https://api.weather.gov/alerts/c"}}
    ]}
    """
    let alerts = NWS.parseAlerts(try JSONDecoder().decode(NWS.AlertResponse.self, from: Data(json.utf8)))
    #expect(alerts.map(\.title) == ["Winter Storm Warning", "Winter Weather Advisory"]) // deduped, severe first
    #expect(alerts[0].severity == .severe)
    #expect(alerts[0].ends == ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")) // falls back to expires
    #expect(alerts[1].detailsURL?.absoluteString == "https://api.weather.gov/alerts/a")
}
