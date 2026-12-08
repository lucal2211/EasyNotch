import Foundation
import Combine

/// Current weather from Open-Meteo (free, no API key) for a city set in Settings.
final class WeatherService: ObservableObject {
    struct Weather: Equatable {
        var place: String
        var temperature: Double
        var high: Double
        var low: Double
        var code: Int
        var isDay: Bool

        var symbol: String {
            switch code {
            case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
            case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
            case 3: return "cloud.fill"
            case 45, 48: return "cloud.fog.fill"
            case 51...57: return "cloud.drizzle.fill"
            case 61...67, 80...82: return "cloud.rain.fill"
            case 71...77, 85, 86: return "cloud.snow.fill"
            case 95...99: return "cloud.bolt.rain.fill"
            default: return "cloud.fill"
            }
        }
    }

    @Published private(set) var weather: Weather?
    @Published private(set) var error: String?

    private var timer: Timer?
    private var cachedCity: String?
    private var cachedCoordinates: (Double, Double, String)?

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 20 * 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let city = AppSettings.shared.weatherCity.trimmingCharacters(in: .whitespaces)
        guard !city.isEmpty else {
            weather = nil
            return
        }
        Task { [weak self] in await self?.load(city: city) }
    }

    private func load(city: String) async {
        do {
            if cachedCity != city || cachedCoordinates == nil {
                cachedCoordinates = try await geocode(city)
                cachedCity = city
            }
            guard let (latitude, longitude, place) = cachedCoordinates else { return }

            var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
            components.queryItems = [
                .init(name: "latitude", value: String(latitude)),
                .init(name: "longitude", value: String(longitude)),
                .init(name: "current", value: "temperature_2m,weather_code,is_day"),
                .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
                .init(name: "timezone", value: "auto"),
                .init(name: "forecast_days", value: "1"),
            ]
            let (data, _) = try await URLSession.shared.data(from: components.url!)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any],
                  let daily = json["daily"] as? [String: Any] else { return }

            let result = Weather(
                place: place,
                temperature: (current["temperature_2m"] as? NSNumber)?.doubleValue ?? 0,
                high: ((daily["temperature_2m_max"] as? [NSNumber])?.first)?.doubleValue ?? 0,
                low: ((daily["temperature_2m_min"] as? [NSNumber])?.first)?.doubleValue ?? 0,
                code: (current["weather_code"] as? NSNumber)?.intValue ?? 0,
                isDay: (current["is_day"] as? NSNumber)?.intValue != 0)
            await MainActor.run {
                self.weather = result
                self.error = nil
            }
        } catch {
            await MainActor.run { self.error = error.localizedDescription }
        }
    }

    private func geocode(_ city: String) async throws -> (Double, Double, String)? {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            .init(name: "name", value: city),
            .init(name: "count", value: "1"),
            .init(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en"),
        ]
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = (json["results"] as? [[String: Any]])?.first,
              let latitude = (result["latitude"] as? NSNumber)?.doubleValue,
              let longitude = (result["longitude"] as? NSNumber)?.doubleValue else { return nil }
        return (latitude, longitude, result["name"] as? String ?? city)
    }
}
