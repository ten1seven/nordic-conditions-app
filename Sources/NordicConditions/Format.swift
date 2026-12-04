import NordicCore
import SwiftUI

enum Prefs {
    static let menubarCenter = "menubarCenterID"
    static let showOpen = "menubarShowOpen"
    static let showSnow = "menubarShowSnow"
    static let showName = "menubarShowName"
    static let showChange = "menubarShowChange"
    static let showAlerts = "menubarShowAlerts"
    static let showTemperature = "menubarShowTemperature"
    /// GroomingSchedule raw value.
    static let groomingSchedule = "groomingSchedule"
    static let weatherMinutes = "weatherRefreshMinutes"
    /// Hourly: Apple's forecasts update about that often, and every request counts against the developer
    /// account's WeatherKit quota, which every copy of the app shares.
    static let defaultWeatherMinutes = 60
    /// JSON-encoded [Center]: the centers the user follows.
    static let centers = "centers.v1"
    /// JSON-encoded OpenHistory: each center's open terrain by day.
    static let openHistory = "openHistory.v1"
    /// Set on a new install until the welcome Add Centers window has been shown.
    static let showWelcomePicker = "showWelcomePicker"
}

/// When to re-read the centers' grooming reports. Groomers mostly post in the morning, so the
/// default checks after the morning reports and again after any midday update.
enum GroomingSchedule: String, CaseIterable, Identifiable {
    case twiceDaily, daily, every6Hours, hourly

    static let `default` = GroomingSchedule.twiceDaily
    var id: String { rawValue }

    var label: String {
        switch self {
        case .twiceDaily: "Twice a day (8 AM and 2 PM)"
        case .daily: "Once a day (8 AM)"
        case .every6Hours: "Every 6 hours"
        case .hourly: "Every hour"
        }
    }

    /// Whether a refresh is due, given the last one.
    func isDue(lastRefresh: Date?, now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let last = lastRefresh else { return true }
        switch self {
        case .every6Hours: return now.timeIntervalSince(last) >= 6 * 3600
        case .hourly: return now.timeIntervalSince(last) >= 3600
        case .twiceDaily, .daily:
            let hours = self == .twiceDaily ? [8, 14] : [8]
            // Due if a scheduled time has passed since the last refresh (today's, or yesterday's after a long sleep).
            let today = calendar.startOfDay(for: now)
            for dayOffset in [0, -1] {
                for hour in hours {
                    guard let day = calendar.date(byAdding: .day, value: dayOffset, to: today),
                          let time = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) else { continue }
                    if time > last && time <= now { return true }
                }
            }
            return false
        }
    }
}

enum Fmt {
    static func percent(_ value: Double?) -> String {
        value.map { "\(Int(($0 * 100).rounded()))%" } ?? "–"
    }

    /// 0", 0.4", 3", 12"
    static func inches(_ value: Double?) -> String {
        guard let value else { return "–" }
        if value < 0.05 { return "0\"" }
        if value < 10, abs(value - value.rounded()) >= 0.05 { return String(format: "%.1f\"", value) }
        return "\(Int(value.rounded()))\""
    }

    static func km(_ value: Double?) -> String {
        guard let value else { return "–" }
        return value < 10 ? String(format: "%.1f km", value) : "\(Int(value.rounded())) km"
    }

    /// "1.2 km" or "4 pts", unsigned.
    static func changeAmount(_ change: OpenChange) -> String {
        let size = abs(change.amount)
        switch change.unit {
        case .km: return size < 10 ? String(format: "%.1f km", size) : "\(Int(size.rounded())) km"
        case .percentPoints: return "\(Int(size.rounded())) pts"
        }
    }

    /// "yesterday", "Dec 1" when the last reading on record is older, or "8:57 AM" / "this morning"
    /// when comparing with today's first reading.
    static func changeSince(_ change: OpenChange) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(change.since) {
            return change.sinceIsDay ? "earlier today" : change.since.formatted(date: .omitted, time: .shortened)
        }
        return calendar.isDateInYesterday(change.since)
            ? "yesterday" : change.since.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Up 1.2 km since yesterday", for tooltips and VoiceOver.
    static func changeSentence(_ change: OpenChange) -> String {
        switch change.direction {
        case .up: "Up \(changeAmount(change)) since \(changeSince(change))"
        case .down: "Down \(changeAmount(change)) since \(changeSince(change))"
        case .same: "No change since \(changeSince(change))"
        }
    }

    static func temperature(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))°F" } ?? "–"
    }

    /// "9:42 AM" today, "Yesterday 4:10 PM", "Mar 22" otherwise.
    static func when(_ date: Date?) -> String {
        guard let date else { return "–" }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if calendar.isDateInYesterday(date) { return "Yesterday " + date.formatted(date: .omitted, time: .shortened) }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: .now)
        return date.formatted(sameYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year())
    }

    /// Where the 24h snow figure comes from, e.g. "Modeled since 5:00 AM (National Weather Service)".
    static func snowSource(_ c: CenterConditions) -> String {
        if c.snow24hIsReported { return "Reported by center" }
        guard let w = c.weather else { return "Weather unavailable" }
        let window = w.pastWindowIsPartial ? "since \(when(w.pastWindowStart))" : "last 24h"
        return "Modeled \(window) (\(w.source))"
    }

    /// Fits under a tile: "since 5:00 AM", "modeled", "reported".
    static func snowSourceShort(_ c: CenterConditions) -> String {
        if c.snow24hIsReported { return "reported" }
        guard let w = c.weather else { return "unavailable" }
        return w.pastWindowIsPartial ? "since \(when(w.pastWindowStart))" : "modeled"
    }

    /// "Trails 2 hr ago · Weather 3 min ago"
    static func freshness(_ c: CenterConditions) -> String {
        var parts = ["Trails \(relative(c.fetchedAt))"]
        if let weather = c.weather { parts.append("Weather \(relative(weather.fetchedAt))") }
        return parts.joined(separator: " · ")
    }

    /// "National Weather Service · until Sat 5:00 PM"
    static func alertDetail(_ alert: WeatherAlertInfo) -> String {
        var parts = [alert.source]
        if let ends = alert.ends {
            let sameDay = Calendar.current.isDateInToday(ends)
            parts.append("until " + (sameDay ? ends.formatted(date: .omitted, time: .shortened)
                                             : ends.formatted(.dateTime.weekday(.abbreviated).hour().minute())))
        }
        return parts.joined(separator: " · ")
    }

    /// "Today", "Sat".
    static func weekday(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? "Today" : date.formatted(.dateTime.weekday(.abbreviated))
    }

    /// "28°", no unit letter, for tight spaces.
    static func degrees(_ value: Double?) -> String { value.map { "\(Int($0.rounded()))°" } ?? "–" }

    /// "Saturday: Heavy Snow, high 28°F, low 15°F, 1.9" of snow, 50% chance of precipitation"
    static func dayForecast(_ day: DayForecast) -> String {
        var parts = ["\(day.date.formatted(.dateTime.weekday(.wide))): \(day.condition)",
                     "high \(temperature(day.highF))", "low \(temperature(day.lowF))"]
        if day.snowIn >= 0.05 { parts.append("\(inches(day.snowIn)) of snow") }
        if let chance = day.precipitationChance { parts.append("\(Int((chance * 100).rounded()))% chance of precipitation") }
        return parts.joined(separator: ", ")
    }

    /// "Light Snow, feels like 12°F, wind 8 mph gusting 20 · Apple Weather, 2:41 PM"
    static func currentWeather(_ weather: WeatherSummary?) -> String {
        guard let weather else { return "Weather unavailable" }
        guard let now = weather.current else { return "Modeled temperature (\(weather.source))" }
        var parts = [now.condition]
        if let feels = now.feelsLikeF, abs(feels - now.temperatureF) >= 2 { parts.append("feels like \(temperature(feels))") }
        if let wind = now.windMph {
            var text = "wind \(Int(wind.rounded())) mph"
            if let gust = now.gustMph, gust > wind + 3 { text += " gusting \(Int(gust.rounded()))" }
            parts.append(text)
        }
        return parts.joined(separator: ", ") + " · \(weather.source), \(when(now.asOf))"
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "never" }
        if abs(date.timeIntervalSinceNow) < 60 { return "just now" }
        return date.formatted(.relative(presentation: .named))
    }
}
