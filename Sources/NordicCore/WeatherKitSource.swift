import CoreLocation
import Foundation
import WeatherKit

/// Apple Weather through WeatherKit. Needs the app to be signed with the WeatherKit entitlement and a
/// provisioning profile (see scripts/build-app.sh); otherwise every call fails and Weather falls back.
public enum WeatherKitSource {
    public static let name = "Apple Weather"

    public static func summary(for coordinate: Coordinate, now: Date = .now, days: Int = 6) async throws -> WeatherSummary {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        // Past hours are history, so the past-24h snowfall is a true rolling window.
        let hourlyQuery = WeatherQuery.hourly(startDate: now.addingTimeInterval(-25 * 3600), endDate: now.addingTimeInterval(25 * 3600))
        let dailyQuery = WeatherQuery.daily(startDate: today, endDate: calendar.date(byAdding: .day, value: days, to: today)!)

        // One request with alerts included, since each request counts against the developer account's
        // WeatherKit quota. Alerts aren't offered everywhere; if that sinks the request, retry without them.
        let current: WeatherKit.CurrentWeather, hourly: Forecast<HourWeather>, daily: Forecast<DayWeather>
        var weatherAlerts: [WeatherAlert] = []
        do {
            let result = try await WeatherService.shared.weather(for: location, including: .current, hourlyQuery, dailyQuery, .alerts)
            (current, hourly, daily) = (result.0, result.1, result.2)
            weatherAlerts = result.3 ?? []
        } catch {
            (current, hourly, daily) = try await WeatherService.shared.weather(for: location, including: .current, hourlyQuery, dailyQuery)
        }

        // Each hour's snowfall covers the hour starting at `date`.
        var snowPast = 0.0, snowNext = 0.0
        let pastStart = now.addingTimeInterval(-24 * 3600), nextEnd = now.addingTimeInterval(24 * 3600)
        for hour in hourly.forecast {
            let inches = hour.snowfallAmount.converted(to: .inches).value
            let end = hour.date.addingTimeInterval(3600)
            snowPast += inches * overlap(hour.date, end, pastStart, now)
            snowNext += inches * overlap(hour.date, end, now, nextEnd)
        }

        let temperature = current.temperature.converted(to: .fahrenheit).value
        let alerts = weatherAlerts.map { alert in
            WeatherAlertInfo(title: alert.summary, severity: severity(alert.severity), source: alert.source,
                             region: alert.region, detailsURL: alert.detailsURL)
        }
        var summary = WeatherSummary(
            snowPast24hIn: snowPast,
            snowNext24hIn: snowNext,
            temperatureF: temperature,
            pastWindowStart: pastStart,
            source: name,
            current: CurrentWeather(
                temperatureF: temperature,
                feelsLikeF: current.apparentTemperature.converted(to: .fahrenheit).value,
                condition: current.condition.description,
                symbol: current.symbolName,
                windMph: current.wind.speed.converted(to: .milesPerHour).value,
                gustMph: current.wind.gust?.converted(to: .milesPerHour).value,
                asOf: current.date
            ),
            daily: daily.forecast.prefix(days).map { day in
                DayForecast(
                    date: calendar.startOfDay(for: day.date),
                    highF: day.highTemperature.converted(to: .fahrenheit).value,
                    lowF: day.lowTemperature.converted(to: .fahrenheit).value,
                    snowIn: day.precipitationAmountByType.snowfallAmount.amount.converted(to: .inches).value,
                    precipitationChance: day.precipitationChance,
                    condition: day.condition.description,
                    symbol: day.symbolName
                )
            },
            fetchedAt: now
        )
        summary.alerts = WeatherAlertInfo.sorted(alerts)
        return summary
    }

    static func severity(_ s: WeatherSeverity) -> WeatherAlertInfo.Severity {
        switch s {
        case .minor: .minor
        case .moderate: .moderate
        case .severe: .severe
        case .extreme: .extreme
        default: .unknown
        }
    }

    /// The Apple Weather mark and legal page that Apple requires next to WeatherKit data.
    public struct Attribution: Sendable, Equatable {
        public var markDarkURL: URL
        public var markLightURL: URL
        public var legalPageURL: URL
    }

    public static func attribution() async throws -> Attribution {
        let a = try await WeatherService.shared.attribution
        return Attribution(markDarkURL: a.combinedMarkDarkURL, markLightURL: a.combinedMarkLightURL,
                           legalPageURL: a.legalPageURL)
    }

    /// Fraction of [start, end) that falls inside [from, to).
    static func overlap(_ start: Date, _ end: Date, _ from: Date, _ to: Date) -> Double {
        let seconds = min(end, to).timeIntervalSince(max(start, from))
        return seconds > 0 ? seconds / end.timeIntervalSince(start) : 0
    }
}
