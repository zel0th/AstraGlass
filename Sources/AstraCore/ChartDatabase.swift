import Foundation

struct SavedChart: Codable, Equatable, Sendable {
    var format = "AstraGlass.chart.v1"
    var title: String
    var place: String
    var input: ChartInput

    func validate() throws {
        guard format == "AstraGlass.chart.v1" else { throw CocoaError(.fileReadCorruptFile) }
        try input.validate()
    }
}

enum ChartCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case person, event
    var id: String { rawValue }
    var title: String {
        switch self {
        case .person: L10n.text("Человек", "Person")
        case .event: L10n.text("Событие", "Event")
        }
    }
}

struct StoredChart: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    var updatedAt: Date
    var chart: SavedChart
    // Optional fields preserve compatibility with database.v1 files.
    var category: ChartCategory? = nil
    var favorite: Bool? = nil
    var isFavorite: Bool { favorite == true }
}

/// Versioned JSON, atomic replacement and a last-good backup. No personal data
/// is written into the app bundle, project directory or a network service.
struct ChartDatabase {
    struct Document: Codable {
        var format = "AstraGlass.database.v1"
        var charts: [StoredChart] = []
    }
    struct ImportResult: Equatable {
        var added = 0
        var updated = 0
        var unchanged = 0
    }
    let url: URL
    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AstraGlass/charts.json")
    }

    func load() throws -> [StoredChart] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try Self.decode(Data(contentsOf: url))
    }

    private static func decode(_ data: Data) throws -> [StoredChart] {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let document = try decoder.decode(Document.self, from: data)
        guard document.format == "AstraGlass.database.v1",
              Set(document.charts.map(\.id)).count == document.charts.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for item in document.charts { try item.chart.validate() }
        return document.charts.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Export the same versioned document used on disk, including record identities.
    func export(to destination: URL) throws {
        try Self.encode(load()).write(to: destination, options: .atomic)
    }

    /// Validate the entire incoming file before touching the database. Newer
    /// revisions win; equal/older revisions and repeated imports are harmless.
    @discardableResult
    func importFile(at source: URL) throws -> ImportResult {
        let incoming = try Self.decode(Data(contentsOf: source))
        var records = Dictionary(uniqueKeysWithValues: try load().map { ($0.id, $0) })
        var result = ImportResult()
        for item in incoming {
            if let existing = records[item.id] {
                if item.updatedAt > existing.updatedAt {
                    records[item.id] = item; result.updated += 1
                } else { result.unchanged += 1 }
            } else { records[item.id] = item; result.added += 1 }
        }
        if result.added + result.updated > 0 { try write(Array(records.values)) }
        return result
    }

    @discardableResult
    func save(_ chart: SavedChart, id: UUID? = nil) throws -> StoredChart {
        try chart.validate()
        var charts = try load() // Never silently overwrite an unreadable database.
        let old = charts.first { $0.id == id }
        let now = Self.nextRevision(after: old?.updatedAt)
        let record = StoredChart(id: old?.id ?? id ?? UUID(), createdAt: old?.createdAt ?? now,
                                 updatedAt: now, chart: chart, category: old?.category, favorite: old?.favorite)
        charts.removeAll { $0.id == record.id }; charts.insert(record, at: 0)
        try write(charts)
        return record
    }

    func updateMetadata(id: UUID, category: ChartCategory?, favorite: Bool) throws {
        var charts = try load()
        guard let index = charts.firstIndex(where: { $0.id == id }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        guard charts[index].category != category || charts[index].isFavorite != favorite else { return }
        charts[index].category = category
        charts[index].favorite = favorite
        charts[index].updatedAt = Self.nextRevision(after: charts[index].updatedAt)
        try write(charts)
    }

    func remove(id: UUID) throws {
        var charts = try load(); charts.removeAll { $0.id == id }; try write(charts)
    }

    /// ISO-8601 storage has one-second precision; two edits in the same
    /// second still need distinct revisions for deterministic merge.
    private static func nextRevision(after previous: Date?) -> Date {
        let now = Date()
        guard let previous else { return now }
        return max(now, previous.addingTimeInterval(1))
    }

    var backupURL: URL { url.deletingLastPathComponent().appendingPathComponent("charts.backup.json") }

    /// The caller explicitly confirms this recovery. Validate backup before
    /// changing anything; preserve any current bytes (even corrupt JSON) under
    /// an independent name and leave the last-good backup untouched.
    @discardableResult
    func restoreBackup() throws -> URL? {
        let restored = try Data(contentsOf: backupURL)
        _ = try Self.decode(restored)
        var previous: URL?
        if FileManager.default.fileExists(atPath: url.path) {
            let copy = url.deletingLastPathComponent().appendingPathComponent("charts.pre-restore-" + UUID().uuidString + ".json")
            try Data(contentsOf: url).write(to: copy, options: .withoutOverwriting)
            previous = copy
        }
        try restored.write(to: url, options: .atomic)
        return previous
    }

    private static func encode(_ charts: [StoredChart]) throws -> Data {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Document(charts: charts.sorted { $0.id.uuidString < $1.id.uuidString }))
    }

    private func write(_ charts: [StoredChart]) throws {
        let data = try Self.encode(charts)
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            try Data(contentsOf: url).write(to: backupURL, options: .atomic)
        }
        try data.write(to: url, options: .atomic)
    }
}
