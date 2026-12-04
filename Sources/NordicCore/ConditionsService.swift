import Foundation

public enum ConditionsService {
    /// Fetches and parses one center's report, then adds weather.
    /// A weather failure is recorded on the result rather than thrown.
    public static func fetch(_ center: Center) async throws -> CenterConditions {
        var conditions = try await fetchReport(center)
        apply(await weather(for: center, conditions: conditions), to: &conditions)
        return conditions
    }

    /// Just the center's own report: trails, grooming, status. No weather.
    public static func fetchReport(_ center: Center) async throws -> CenterConditions {
        try parse(html: try await Fetch.html(center.reportURL), for: center)
    }

    /// Weather at the center, preferring the coordinates its report gives.
    public static func weather(for center: Center, conditions: CenterConditions?) async -> Result<WeatherSummary, Error> {
        let coordinate = conditions?.coordinate ?? center.coordinate
        guard coordinate != Coordinate(0, 0) else { return .failure(SourceError.missing("the center's location")) }
        do { return .success(try await Weather.summary(for: coordinate)) } catch { return .failure(error) }
    }

    public static func apply(_ result: Result<WeatherSummary, Error>, to conditions: inout CenterConditions) {
        switch result {
        case .success(let weather):
            conditions.weather = weather
            conditions.weatherError = nil
        case .failure(let error):
            conditions.weatherError = error.localizedDescription
        }
    }

    public static func parse(html: String, for center: Center) throws -> CenterConditions {
        switch center.source {
        case .nordicPulse(let clubID):
            try NordicPulseParser.parse(html: html, clubID: clubID, centerID: center.id)
        case .breckenridgeNordic:
            try BreckenridgeParser.parse(html: html, centerID: center.id)
        case .friscoNordic:
            try FriscoParser.parse(html: html, centerID: center.id)
        }
    }

}
