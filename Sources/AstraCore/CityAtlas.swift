import Foundation

/// The offline GeoNames atlas shipped with Astrolog. Its longitude convention is
/// west-positive; AstraGlass stores geographic longitude east-positive.
public struct AtlasCity: Codable, Hashable, Identifiable, Sendable {
    public let name: String
    public let region: String
    public let latitude: Double
    public let longitude: Double
    public let timeZoneIdentifier: String
    public var id: String { "\(region)|\(name)|\(latitude)|\(longitude)" }
    public var regionLabel: String {
        guard region == region.lowercased() else { return region }
        let canadianProvinces: Set<String> = ["ab", "bc", "mb", "nb", "nf", "nl", "ns", "nt", "nu", "on", "pe", "qc", "sk", "yt"]
        return (canadianProvinces.contains(region) ? "CA-" : "US-") + region.uppercased()
    }
    public var label: String { "\(name) · \(regionLabel)" }
}

public final class CityAtlas: Sendable {
    public let cities: [AtlasCity]
    private let searchNames: [String]
    public static let shared = CityAtlas()

    public init(url: URL? = nil) {
        let resources = Bundle.main.resourceURL
        let candidates = [url, resources?.appendingPathComponent("Engine/atlas.as"),
                          resources?.appendingPathComponent("atlas.as")].compactMap { $0 }
        let source = candidates.lazy.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.first ?? ""
        cities = Self.parse(source)
        searchNames = cities.map { Self.normalize($0.name + " " + $0.regionLabel + " " + Self.aliases[$0.name, default: ""]) }
    }

    public static func parse(_ source: String) -> [AtlasCity] {
        var zone = ""
        var result: [AtlasCity] = []
        for line in source.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count >= 4, let westLongitude = Double(fields[0]),
                  let latitude = Double(fields[1]), (-180...180).contains(westLongitude),
                  (-90...90).contains(latitude) else { continue }
            if fields.count >= 5, !fields[4].isEmpty { zone = String(fields[4]).trimmingCharacters(in: .whitespaces) }
            guard !zone.isEmpty else { continue }
            result.append(AtlasCity(name: String(fields[3]), region: String(fields[2]),
                                    latitude: latitude, longitude: -westLongitude, timeZoneIdentifier: zone))
        }
        return result
    }

    public func city(id: String?) -> AtlasCity? {
        guard let id else { return nil }
        return cities.first { $0.id == id }
    }

    public func search(_ query: String, limit: Int = 8) -> [AtlasCity] {
        let needle = Self.normalize(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard limit > 0 else { return [] }
        if needle.isEmpty {
            let popular = [("Moscow", "RU"), ("Saint Petersburg", "RU"), ("Helsinki", "FI"), ("Belgrade", "RS"), ("London", "GB"), ("Paris", "FR"), ("New York City", "ny")]
            let featured = popular.compactMap { name, region in cities.first { $0.name == name && $0.region == region } }
            let ids = Set(featured.map(\.id))
            return Array((featured + cities.filter { !ids.contains($0.id) }).prefix(limit))
        }
        let tokens = needle.split(separator: " ").map(String.init)
        let hits = cities.indices.filter { i in tokens.allSatisfy { searchNames[i].contains($0) } }
        let ranked = hits.sorted { a, b in
            let aExact = Self.normalize(cities[a].name) == needle || Self.normalize(Self.aliases[cities[a].name, default: ""]) == needle
            let bExact = Self.normalize(cities[b].name) == needle || Self.normalize(Self.aliases[cities[b].name, default: ""]) == needle
            if aExact != bExact { return aExact }
            let aPrefix = searchNames[a].hasPrefix(needle), bPrefix = searchNames[b].hasPrefix(needle)
            if aPrefix != bPrefix { return aPrefix }
            return cities[a].label.localizedStandardCompare(cities[b].label) == .orderedAscending
        }
        return ranked.prefix(limit).map { cities[$0] }
    }

    private static func normalize(_ value: String) -> String {
        // Keep both Cyrillic aliases and Latin atlas names searchable; case and
        // diacritics do not affect a match. Do not silently pick a same-name city.
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "ё", with: "е")
    }

    private static let aliases: [String: String] = [
        "Moscow": "Москва", "Saint Petersburg": "Санкт-Петербург Петербург Санкт Петербург",
        "Helsinki": "Хельсинки", "Greenwich": "Гринвич", "New York City": "Нью-Йорк Нью Йорк",
        "London": "Лондон", "Paris": "Париж", "Berlin": "Берлин", "Rome": "Рим",
        "Belgrade": "Белград", "Novi Sad": "Нови-Сад Нови Сад", "Dubai": "Дубай",
        "Kiev": "Киев Київ", "Kyiv": "Киев Київ", "Minsk": "Минск",
        "Tallinn": "Таллин Таллинн", "Riga": "Рига", "Vilnius": "Вильнюс",
        "Yekaterinburg": "Екатеринбург", "Novosibirsk": "Новосибирск", "Kazan": "Казань",
        "Nizhniy Novgorod": "Нижний Новгород", "Samara": "Самара", "Omsk": "Омск",
        "Rostov-na-Donu": "Ростов-на-Дону Ростов на Дону", "Rostov-on-Don": "Ростов-на-Дону Ростов на Дону",
        "Krasnodar": "Краснодар", "Sochi": "Сочи", "Vladivostok": "Владивосток",
        "Irkutsk": "Иркутск", "Krasnoyarsk": "Красноярск", "Kaliningrad": "Калининград",
        "Chelyabinsk": "Челябинск", "Ufa": "Уфа", "Perm": "Пермь", "Voronezh": "Воронеж",
        "Volgograd": "Волгоград", "Saratov": "Саратов", "Yaroslavl": "Ярославль",
        "Tbilisi": "Тбилиси", "Yerevan": "Ереван", "Baku": "Баку", "Almaty": "Алматы",
        "Astana": "Астана", "Tashkent": "Ташкент", "Bishkek": "Бишкек", "Istanbul": "Стамбул"
    ]
}

public struct CivilTimeMatch: Equatable, Sendable {
    public let date: Date
    public let utcOffset: Double
    public let isDaylightSavingTime: Bool
    public let abbreviation: String
    public let dataVersion: String?
    public var offsetLabel: String {
        let total = Int((abs(utcOffset) * 3600).rounded())
        let main = String(format: "UTC%@%02d:%02d", utcOffset < 0 ? "−" : "+", total / 3600, (total % 3600) / 60)
        return total % 60 == 0 ? main : main + String(format: ":%02d", total % 60)
    }
}

public enum CivilTimeError: Error, Sendable {
    case invalidDate, unsupportedCalendar, unknownTimeZone, nonexistentTime
}

public enum CivilTimeResolver {
    /// Returns every instant matching a local wall clock. Two results mean the
    /// clock was set back; zero is reported as a gap, never silently shifted.
    /// Gregorian dates from 1583 match ChartInput's calendar convention.
    public static func matches(_ input: ChartInput, timeZoneIdentifier: String) throws -> [CivilTimeMatch] {
        try matches(input, timeZoneIdentifier: timeZoneIdentifier, history: .app)
    }

    static func matches(_ input: ChartInput, timeZoneIdentifier: String, history: TimeZoneHistory) throws -> [CivilTimeMatch] {
        guard input.year >= 1583 else { throw CivilTimeError.unsupportedCalendar }
        guard (1...12).contains(input.month), (1...31).contains(input.day),
              (0...23).contains(input.hour), (0...59).contains(input.minute) else { throw CivilTimeError.invalidDate }
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let components = DateComponents(year: input.year, month: input.month, day: input.day, hour: input.hour, minute: input.minute, second: 0)
        guard let wall = utcCalendar.date(from: components), sameCivilTime(wall, input: input, calendar: utcCalendar) else { throw CivilTimeError.invalidDate }
        let includeDST = input.accountsForDaylightSavingTime ?? true
        // Use one complete rule source for the wall clock and all its candidate instants.
        // Mixing sources around a transition can create a false gap or occurrence.
        let range = 48.0 * 3600
        let begin = wall.addingTimeInterval(-range)
        let end = wall.addingTimeInterval(range)
        var version: String?
        var localValue: ((Date) -> TZifRules.Value?)?
        for snapshot in history.available {
            if let rules = snapshot.rules(timeZoneIdentifier), rules.covers(begin, through: end, includeDST: includeDST) {
                version = snapshot.version
                localValue = { rules.value(at: $0, includeDST: includeDST) }
                break
            }
        }
        let value: (Date) -> TZifRules.Value?
        if let localValue {
            value = localValue
        } else {
            guard let zone = TimeZone(identifier: timeZoneIdentifier) else { throw CivilTimeError.unknownTimeZone }
            value = { instant in
                let total = zone.secondsFromGMT(for: instant)
                let offset = includeDST ? total : total - Int(zone.daylightSavingTimeOffset(for: instant).rounded())
                return TZifRules.Value(offset: offset, isDST: includeDST && zone.isDaylightSavingTime(for: instant),
                                       abbreviation: includeDST ? (zone.abbreviation(for: instant) ?? timeZoneIdentifier) : "")
            }
        }
        // Sample both sides of seasonal and civil base-offset transitions.
        // Validate candidates by roundtrip. Standard-time mode deliberately
        // ignores seasonal gaps/folds, but keeps real changes to the base offset.
        let offsets = Set(stride(from: -48, through: 48, by: 3).compactMap {
            value(wall.addingTimeInterval(Double($0) * 3600))?.offset
        })
        let results = offsets.compactMap { offset -> CivilTimeMatch? in
            let candidate = wall.addingTimeInterval(-Double(offset))
            guard let actual = value(candidate), actual.offset == offset,
                  sameCivilTime(candidate.addingTimeInterval(Double(actual.offset)), input: input, calendar: utcCalendar)
            else { return nil }
            return CivilTimeMatch(date: candidate, utcOffset: Double(offset) / 3600,
                                  isDaylightSavingTime: actual.isDST,
                                  abbreviation: actual.abbreviation.isEmpty ? timeZoneIdentifier : actual.abbreviation,
                                  dataVersion: version)
        }.sorted { $0.date < $1.date }
        guard !results.isEmpty else { throw CivilTimeError.nonexistentTime }
        return results
    }

    /// Convert an absolute instant using the same complete IANA rule source
    /// as matches(_:). Preserve the distinction between two repeated minutes.
    static func input(at instant: Date, template: ChartInput, history: TimeZoneHistory = .app) throws -> ChartInput {
        try template.validate()
        guard instant.timeIntervalSinceReferenceDate.isFinite else { throw CivilTimeError.invalidDate }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let offsetAt: (Date) -> Double?
        let automatic = template.usesAutomaticTimeZone == true
        if automatic {
            guard let zoneID = template.timeZoneIdentifier else { throw CivilTimeError.unknownTimeZone }
            let includeDST = template.accountsForDaylightSavingTime ?? true
            let range: TimeInterval = 49 * 3600
            let begin = instant.addingTimeInterval(-range), end = instant.addingTimeInterval(range)
            if let rule = history.available.lazy.compactMap({ snapshot -> TZifRules? in
                guard let rules = snapshot.rules(zoneID), rules.covers(begin, through: end, includeDST: includeDST) else { return nil }
                return rules
            }).first {
                offsetAt = { rule.value(at: $0, includeDST: includeDST).map { Double($0.offset) / 3600 } }
            } else {
                guard let zone = TimeZone(identifier: zoneID) else { throw CivilTimeError.unknownTimeZone }
                offsetAt = { date in
                    let total = zone.secondsFromGMT(for: date)
                    return Double(includeDST ? total : total - Int(zone.daylightSavingTimeOffset(for: date).rounded())) / 3600
                }
            }
        } else { offsetAt = { _ in template.utcOffset } }
        // A transition can occur inside the 30-second rounding interval:
        // consider offsets either side rather than rounding into a DST gap.
        // Historic offsets may include seconds, so round the LOCAL clock.
        let offsets = Set([-60.0, 0.0, 60.0].compactMap { offsetAt(instant.addingTimeInterval($0)) })
        var best: (input: ChartInput, difference: TimeInterval)?
        var supportedDate = false
        for offset in offsets.sorted() {
            let wall = instant.addingTimeInterval(offset * 3600)
            let rounded = Date(timeIntervalSinceReferenceDate: (wall.timeIntervalSinceReferenceDate / 60).rounded() * 60)
            let parts = calendar.dateComponents([.era, .year, .month, .day, .hour, .minute], from: rounded)
            guard parts.era == 1, let year = parts.year, year >= 1583,
                  let month = parts.month, let day = parts.day, let hour = parts.hour, let minute = parts.minute else { continue }
            supportedDate = true
            var result = template
            result.year = year; result.month = month; result.day = day; result.hour = hour; result.minute = minute
            result.utcOffset = offset
            try result.validate()
            let difference: TimeInterval
            if automatic, let zoneID = template.timeZoneIdentifier {
                let matches: [CivilTimeMatch]
                do { matches = try CivilTimeResolver.matches(result, timeZoneIdentifier: zoneID, history: history) }
                catch CivilTimeError.nonexistentTime { continue }
                guard let match = matches.min(by: { abs($0.date.timeIntervalSince(instant)) < abs($1.date.timeIntervalSince(instant)) }) else { continue }
                result.utcOffset = match.utcOffset
                difference = abs(match.date.timeIntervalSince(instant))
            } else { difference = abs(rounded.addingTimeInterval(-offset * 3600).timeIntervalSince(instant)) }
            if difference <= 31 && (best.map { difference < $0.difference } ?? true) {
                best = (result, difference)
            }
        }
        guard supportedDate else { throw CivilTimeError.unsupportedCalendar }
        guard let best else { throw CivilTimeError.nonexistentTime }
        return best.input
    }

    private static func sameCivilTime(_ date: Date, input: ChartInput, calendar: Calendar) -> Bool {
        let c = calendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second], from: date)
        return c.era == 1 && c.year == input.year && c.month == input.month && c.day == input.day &&
            c.hour == input.hour && c.minute == input.minute && c.second == 0
    }
}
