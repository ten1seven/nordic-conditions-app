import Foundation

/// Snowfall, current conditions and the daily forecast for a center's coordinates. None of the
/// centers reliably publish a 24h snowfall number, so this fills the gap.
///
/// Tries Apple Weather (WeatherKit) first, then Open-Meteo (a true rolling 24h window), then the
/// National Weather Service, whose grid data only reaches back to early today.
public enum Weather {
    public static func summary(for coordinate: Coordinate, now: Date = .now) async throws -> WeatherSummary {
        var failures: [String] = []
        do { return try await WeatherKitSource.summary(for: coordinate, now: now) }
        catch { failures.append("Apple Weather: \(error.localizedDescription)") }
        // Without Apple Weather, alerts come from the NWS (US only).
        async let alerts = try? NWS.alerts(for: coordinate)
        do {
            var summary = try await OpenMeteo.summary(for: coordinate, now: now)
            summary.alerts = await alerts ?? []
            return summary
        } catch { failures.append("Open-Meteo: \(error.localizedDescription)") }
        do {
            var summary = try await NWS.summary(for: coordinate, now: now)
            summary.alerts = await alerts ?? []
            return summary
        } catch { failures.append("NWS: \(error.localizedDescription)") }
        throw WeatherError(message: failures.joined(separator: "; "))
    }

    struct WeatherError: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    static func get(_ url: URL, timeout: TimeInterval = 15) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        // NWS requires a User-Agent identifying the application.
        request.setValue("NordicConditions/1.0 (macOS menubar app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SourceError.http(http.statusCode, url)
        }
        return data
    }
}

/// open-meteo.com: free, no API key, hourly snowfall with past hours included.
public enum OpenMeteo {
    struct Response: Decodable {
        struct Hourly: Decodable {
            var time: [String]
            var snowfall: [Double?]
            var temperature_2m: [Double?]
        }
        struct Current: Decodable {
            var time: String
            var temperature_2m: Double?
            var apparent_temperature: Double?
            var weather_code: Int?
            var wind_speed_10m: Double?
            var wind_gusts_10m: Double?
        }
        struct Daily: Decodable {
            var time: [String]
            var weather_code: [Int?]
            var temperature_2m_max: [Double?]
            var temperature_2m_min: [Double?]
            var snowfall_sum: [Double?]
            var precipitation_probability_max: [Double?]
        }
        var hourly: Hourly
        var current: Current?
        var daily: Daily?
        /// Times are local to the location (timezone=auto); this is their offset from UTC.
        var utc_offset_seconds: Int?
    }

    public static func summary(for coordinate: Coordinate, now: Date = .now) async throws -> WeatherSummary {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", coordinate.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", coordinate.longitude)),
            .init(name: "hourly", value: "snowfall,temperature_2m"),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_gusts_10m"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,snowfall_sum,precipitation_probability_max"),
            .init(name: "past_days", value: "1"),
            .init(name: "forecast_days", value: "6"),
            .init(name: "timezone", value: "auto"),
            .init(name: "temperature_unit", value: "fahrenheit"),
            .init(name: "precipitation_unit", value: "inch"),
            .init(name: "wind_speed_unit", value: "mph"),
        ]
        let data = try await Weather.get(components.url!, timeout: 10)
        return try summarize(try JSONDecoder().decode(Response.self, from: data), now: now)
    }

    static func summarize(_ response: Response, now: Date) throws -> WeatherSummary {
        let zone = TimeZone(secondsFromGMT: response.utc_offset_seconds ?? 0) ?? .gmt
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"

        let past = now.addingTimeInterval(-24 * 3600)
        let next = now.addingTimeInterval(24 * 3600)
        var snowPast = 0.0, snowNext = 0.0
        var temperature: Double?
        var closest = Double.infinity

        for (i, stamp) in response.hourly.time.enumerated() {
            guard let time = formatter.date(from: stamp) else { continue }
            // Each hourly snowfall value is the total for the hour ending at `time`.
            let snow = i < response.hourly.snowfall.count ? response.hourly.snowfall[i] ?? 0 : 0
            if time > past && time <= now { snowPast += snow }
            if time > now && time <= next { snowNext += snow }
            let gap = abs(time.timeIntervalSince(now))
            if gap < closest, i < response.hourly.temperature_2m.count, let t = response.hourly.temperature_2m[i] {
                closest = gap
                temperature = t
            }
        }
        var current: CurrentWeather?
        if let c = response.current, let t = c.temperature_2m {
            let (text, symbol) = WMO.describe(c.weather_code)
            current = CurrentWeather(temperatureF: t, feelsLikeF: c.apparent_temperature, condition: text, symbol: symbol,
                                     windMph: c.wind_speed_10m, gustMph: c.wind_gusts_10m,
                                     asOf: formatter.date(from: c.time) ?? now)
            temperature = t
        }

        var days: [DayForecast] = []
        if let d = response.daily {
            let dayFormatter = DateFormatter()
            dayFormatter.locale = Locale(identifier: "en_US_POSIX")
            dayFormatter.timeZone = .current
            dayFormatter.dateFormat = "yyyy-MM-dd"
            let today = Calendar.current.startOfDay(for: now)
            for (i, stamp) in d.time.enumerated() {
                guard let date = dayFormatter.date(from: stamp), date >= today else { continue }
                func at<T>(_ list: [T?]) -> T? { i < list.count ? list[i] : nil }
                let (text, symbol) = WMO.describe(at(d.weather_code))
                days.append(DayForecast(date: date, highF: at(d.temperature_2m_max), lowF: at(d.temperature_2m_min),
                                        snowIn: at(d.snowfall_sum) ?? 0,
                                        precipitationChance: at(d.precipitation_probability_max).map { $0 / 100 },
                                        condition: text, symbol: symbol))
            }
        }

        return WeatherSummary(
            snowPast24hIn: snowPast, snowNext24hIn: snowNext, temperatureF: temperature,
            pastWindowStart: past, source: "Open-Meteo", current: current, daily: days, fetchedAt: now
        )
    }
}

/// WMO weather interpretation codes, as Open-Meteo reports them.
enum WMO {
    static func describe(_ code: Int?) -> (String, String) {
        switch code {
        case 0?: ("Clear", "sun.max.fill")
        case 1?: ("Mostly Clear", "sun.max.fill")
        case 2?: ("Partly Cloudy", "cloud.sun.fill")
        case 3?: ("Cloudy", "cloud.fill")
        case 45?, 48?: ("Fog", "cloud.fog.fill")
        case 51?, 53?, 55?, 56?, 57?: ("Drizzle", "cloud.drizzle.fill")
        case 61?, 63?, 80?, 81?: ("Rain", "cloud.rain.fill")
        case 65?, 82?: ("Heavy Rain", "cloud.heavyrain.fill")
        case 66?, 67?: ("Freezing Rain", "cloud.sleet.fill")
        case 71?, 85?: ("Light Snow", "cloud.snow.fill")
        case 73?: ("Snow", "cloud.snow.fill")
        case 75?, 86?: ("Heavy Snow", "snowflake")
        case 77?: ("Snow Grains", "cloud.snow.fill")
        case 95?, 96?, 99?: ("Thunderstorms", "cloud.bolt.rain.fill")
        default: ("–", "questionmark")
        }
    }
}

/// api.weather.gov: free, US only. Grid data covers from early today onward,
/// in blocks like "2026-12-03T12:00:00+00:00/PT6H".
public enum NWS {
    struct Points: Decodable {
        struct Properties: Decodable { var forecastGridData: URL }
        var properties: Properties
    }

    struct Grid: Decodable {
        struct Series: Decodable {
            struct Value: Decodable {
                var validTime: String
                var value: Double?
            }
            var uom: String?
            var values: [Value]
        }
        struct Properties: Decodable {
            var snowfallAmount: Series
            var temperature: Series
            var apparentTemperature: Series?
            var maxTemperature: Series?
            var minTemperature: Series?
            var probabilityOfPrecipitation: Series?
            var skyCover: Series?
            var windSpeed: Series?
            var windGust: Series?
        }
        var properties: Properties
    }

    struct AlertResponse: Decodable {
        struct Feature: Decodable {
            struct Properties: Decodable {
                var event: String
                var severity: String?
                var senderName: String?
                var areaDesc: String?
                var ends: String?
                var expires: String?
                var id: String?
            }
            var properties: Properties
        }
        var features: [Feature]
    }

    /// Active alerts at a point: api.weather.gov/alerts/active?point=lat,lon
    public static func alerts(for coordinate: Coordinate) async throws -> [WeatherAlertInfo] {
        let url = URL(string: String(format: "https://api.weather.gov/alerts/active?point=%.4f,%.4f",
                                     coordinate.latitude, coordinate.longitude))!
        return parseAlerts(try JSONDecoder().decode(AlertResponse.self, from: try await Weather.get(url)))
    }

    static func parseAlerts(_ response: AlertResponse) -> [WeatherAlertInfo] {
        let iso = ISO8601DateFormatter()
        return WeatherAlertInfo.sorted(response.features.map { f in
            let p = f.properties
            let severity: WeatherAlertInfo.Severity = switch p.severity?.lowercased() {
            case "extreme": .extreme
            case "severe": .severe
            case "moderate": .moderate
            case "minor": .minor
            default: .unknown
            }
            return WeatherAlertInfo(title: p.event, severity: severity, source: p.senderName ?? "National Weather Service",
                                    region: p.areaDesc, detailsURL: p.id.flatMap(URL.init(string:)),
                                    ends: (p.ends ?? p.expires).flatMap { iso.date(from: $0) })
        })
    }

    nonisolated(unsafe) private static var gridURLs: [Coordinate: URL] = [:]
    private static let lock = NSLock()

    public static func summary(for coordinate: Coordinate, now: Date = .now) async throws -> WeatherSummary {
        let gridURL: URL
        if let cached = lock.withLock({ gridURLs[coordinate] }) {
            gridURL = cached
        } else {
            let pointsURL = URL(string: String(format: "https://api.weather.gov/points/%.4f,%.4f", coordinate.latitude, coordinate.longitude))!
            gridURL = try JSONDecoder().decode(Points.self, from: try await Weather.get(pointsURL)).properties.forecastGridData
            lock.withLock { gridURLs[coordinate] = gridURL }
        }
        let grid = try JSONDecoder().decode(Grid.self, from: try await Weather.get(gridURL, timeout: 20))
        return summarize(grid, now: now)
    }

    static func summarize(_ grid: Grid, now: Date) -> WeatherSummary {
        let snow = blocks(grid.properties.snowfallAmount)
        let mmToIn = (grid.properties.snowfallAmount.uom ?? "wmoUnit:mm").hasSuffix("mm") ? 1 / 25.4 : 1 / 0.0254

        let windowStart = max(now.addingTimeInterval(-24 * 3600), snow.map(\.start).min() ?? now)
        let windowEnd = now.addingTimeInterval(24 * 3600)
        // Blocks straddling a window edge are prorated by overlap.
        func total(_ from: Date, _ to: Date) -> Double {
            snow.reduce(0) { sum, block in
                let overlap = min(block.end, to).timeIntervalSince(max(block.start, from))
                guard overlap > 0 else { return sum }
                return sum + block.value * overlap / block.end.timeIntervalSince(block.start)
            }
        }

        let p = grid.properties
        func fahrenheit(_ c: Double) -> Double { c * 9 / 5 + 32 }
        func valueNow(_ series: Grid.Series?) -> Double? {
            series.flatMap { blocks($0).first { $0.start <= now && now < $0.end }?.value }
        }
        // NWS wind is km/h.
        func mph(_ series: Grid.Series?) -> Double? { valueNow(series).map { $0 / 1.609 } }

        let temperatureC = valueNow(p.temperature)
        var current: CurrentWeather?
        if let temperatureC {
            let snowingNow = total(now.addingTimeInterval(-1800), now.addingTimeInterval(1800)) * mmToIn > 0.01
            let (text, symbol) = describe(snow: snowingNow ? 1 : 0, sky: valueNow(p.skyCover))
            current = CurrentWeather(temperatureF: fahrenheit(temperatureC), feelsLikeF: valueNow(p.apparentTemperature).map(fahrenheit),
                                     condition: text, symbol: symbol, windMph: mph(p.windSpeed), gustMph: mph(p.windGust),
                                     asOf: now)
        }

        // Daily forecast for today and the next five days, by local day.
        var days: [DayForecast] = []
        let calendar = Calendar.current
        let maxes = p.maxTemperature.map(blocks) ?? [], mins = p.minTemperature.map(blocks) ?? []
        let pops = p.probabilityOfPrecipitation.map(blocks) ?? [], skies = p.skyCover.map(blocks) ?? []
        var day = calendar.startOfDay(for: now)
        for _ in 0..<6 {
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            func within(_ list: [Block]) -> [Block] { list.filter { $0.start < next && $0.end > day } }
            let high = within(maxes).map(\.value).max(), low = within(mins).map(\.value).min()
            guard high != nil || low != nil else { break }
            let snow = total(day, next) * mmToIn
            let sky = within(skies).map(\.value)
            let (text, symbol) = describe(snow: snow, sky: sky.isEmpty ? nil : sky.reduce(0, +) / Double(sky.count))
            days.append(DayForecast(date: day, highF: high.map(fahrenheit), lowF: low.map(fahrenheit), snowIn: snow,
                                    precipitationChance: within(pops).map(\.value).max().map { $0 / 100 },
                                    condition: text, symbol: symbol))
            day = next
        }

        return WeatherSummary(
            snowPast24hIn: total(windowStart, now) * mmToIn,
            snowNext24hIn: total(now, windowEnd) * mmToIn,
            temperatureF: temperatureC.map(fahrenheit),
            pastWindowStart: windowStart,
            source: "National Weather Service",
            current: current,
            daily: days,
            fetchedAt: now
        )
    }

    /// NWS grid data has no condition codes; approximate from snowfall (inches) and sky cover (%).
    static func describe(snow: Double, sky: Double?) -> (String, String) {
        if snow >= 2 { return ("Snow", "cloud.snow.fill") }
        if snow >= 0.1 { return ("Light Snow", "cloud.snow.fill") }
        switch sky {
        case let s? where s >= 70: return ("Cloudy", "cloud.fill")
        case let s? where s >= 30: return ("Partly Cloudy", "cloud.sun.fill")
        case _?: return ("Clear", "sun.max.fill")
        case nil: return ("–", "questionmark")
        }
    }

    struct Block { var start: Date; var end: Date; var value: Double }

    static func blocks(_ series: Grid.Series) -> [Block] {
        let iso = ISO8601DateFormatter()
        return series.values.compactMap { item in
            let parts = item.validTime.split(separator: "/")
            guard parts.count == 2, let value = item.value,
                  let start = iso.date(from: String(parts[0])),
                  let duration = duration(String(parts[1])), duration > 0 else { return nil }
            return Block(start: start, end: start.addingTimeInterval(duration), value: value)
        }
    }

    /// ISO 8601 durations as NWS uses them: P1D, PT6H, P7DT13H, PT30M.
    static func duration(_ text: String) -> TimeInterval? {
        guard let m = HTML.firstMatch(#"^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?)?$"#, in: text) else { return nil }
        let d = Double(m[0]) ?? 0, h = Double(m[1]) ?? 0, min = Double(m[2]) ?? 0
        return d * 86400 + h * 3600 + min * 60
    }
}
