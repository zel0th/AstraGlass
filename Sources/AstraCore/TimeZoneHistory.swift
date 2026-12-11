import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// App-local IANA rules; never changes the macOS time zone or a saved chart.
struct TimeZoneHistory: Sendable {
    static let source = URL(string: "https://data.iana.org/time-zones/tzdata-latest.tar.gz")!
    private static let installLock = NSLock()
    private static let futureLimit: Int64 = 13_601_088_000 // 2401-01-01 UTC
    private static let downloadLimit = 2 * 1024 * 1024
    private static let archiveLimit = 8 * 1024 * 1024
    private static let files = ["version", "africa", "antarctica", "asia", "australasia", "europe", "northamerica", "southamerica", "etcetera", "factory", "backward"]
    private static let probes = ["Etc/UTC", "Europe/Moscow", "Europe/Berlin", "America/New_York", "Asia/Kathmandu", "Australia/Lord_Howe"]

    let storage: URL
    let bundled: URL?
    let compiler: URL
    static var app: Self {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Self(storage: support.appendingPathComponent("AstraGlass/TimeZones"),
                    bundled: Bundle.main.resourceURL?.appendingPathComponent("TimeZones"),
                    compiler: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/zic"))
    }

    struct Snapshot: Sendable {
        let version: String
        let root: URL
        func rules(_ name: String) -> TZifRules? {
            guard TimeZoneHistory.safeZoneName(name) else { return nil }
            let zoneRoot = root.appendingPathComponent("zoneinfo").resolvingSymlinksInPath().standardizedFileURL
            let file = zoneRoot.appendingPathComponent(name).resolvingSymlinksInPath().standardizedFileURL
            guard file.path.hasPrefix(zoneRoot.path + "/"),
                  let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  (44...262_144).contains(size), let data = try? Data(contentsOf: file) else { return nil }
            return try? TZifRules(data)
        }
    }

    private struct Manifest: Codable { let id: UUID; let version: String }
    private var manifestURL: URL { storage.appendingPathComponent("active.json") }
    private var versionsURL: URL { storage.appendingPathComponent("snapshots") }
    var available: [Snapshot] {
        var result: [Snapshot] = []
        if let size = try? manifestURL.resourceValues(forKeys: [.fileSizeKey]).fileSize, (2..<4096).contains(size),
           let data = try? Data(contentsOf: manifestURL), data.count < 4096,
           let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
           let installed = snapshot(at: versionsURL.appendingPathComponent(manifest.id.uuidString)),
           installed.version == manifest.version {
            result.append(installed)
        }
        if let bundled, let builtIn = snapshot(at: bundled) { result.append(builtIn) }
        return result.sorted { $0.version > $1.version }
    }
    var version: String? { available.first?.version }

    private func snapshot(at root: URL) -> Snapshot? {
        let versionFile = root.appendingPathComponent("version")
        guard let size = try? versionFile.resourceValues(forKeys: [.fileSizeKey]).fileSize, (5...9).contains(size),
              let data = try? Data(contentsOf: versionFile), let version = Self.parseVersion(data) else { return nil }
        return Snapshot(version: version, root: root)
    }

    enum UpdateError: Error { case download, archive, source, compile, validate }

    func update() async throws -> String {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: Self.source, cachePolicy: .reloadIgnoringLocalCacheData)
        request.addValue("application/x-gzip, application/octet-stream", forHTTPHeaderField: "Accept")
        #if canImport(Darwin)
        let (bytes, response) = try await session.bytes(for: request)
        guard Self.validResponse(response) else { throw UpdateError.download }
        var data = Data()
        for try await byte in bytes {
            guard data.count < Self.downloadLimit else { throw UpdateError.download }
            data.append(byte)
        }
        #else
        let (data, response) = try await session.data(for: request)
        guard Self.validResponse(response) else { throw UpdateError.download }
        #endif
        try Task.checkCancellation()
        return try installArchive(data)
    }

    private static func validResponse(_ response: URLResponse) -> Bool {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == source, response.expectedContentLength <= Int64(downloadLimit) else { return false }
        return true
    }

    /// The public URL pins transport origin; the tar is never unpacked to disk.
    /// Only known files are copied, and zic's Zone/Link output names are checked.
    func installArchive(_ compressed: Data) throws -> String {
        Self.installLock.lock()
        defer { Self.installLock.unlock() }
        guard (2...Self.downloadLimit).contains(compressed.count), compressed.prefix(2) == Data([0x1f, 0x8b]) else {
            throw UpdateError.archive
        }
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.appendingPathComponent("AstraGlass-TZ-" + UUID().uuidString)
        try fm.createDirectory(at: sandbox, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: sandbox) }
        let archive = sandbox.appendingPathComponent("upstream.tar.gz")
        try compressed.write(to: archive)
        let unpacked = try Self.process(URL(fileURLWithPath: "/usr/bin/gzip"), ["-dc", archive.path],
                                        cwd: sandbox, outputLimit: Self.archiveLimit)
        let sources = try Self.tarMembers(unpacked)
        guard let versionData = sources["version"], let version = Self.parseVersion(versionData) else { throw UpdateError.source }
        if let current = self.version, current >= version { return current }
        let inputs = try Self.files.dropFirst().map { name -> String in
            guard let data = sources[name], Self.validateSource(data) else { throw UpdateError.source }
            let url = sandbox.appendingPathComponent(name)
            try data.write(to: url)
            return url.path
        }
        guard fm.isExecutableFile(atPath: compiler.path) else { throw UpdateError.compile }
        try fm.createDirectory(at: versionsURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let id = UUID()
        let destination = versionsURL.appendingPathComponent(id.uuidString)
        let output = destination.appendingPathComponent("zoneinfo")
        try fm.createDirectory(at: destination, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var activated = false
        defer { if !activated { try? fm.removeItem(at: destination) } }
        try fm.createDirectory(at: output, withIntermediateDirectories: false)
        _ = try Self.process(compiler,
                             ["-b", "fat", "-R", "@\(Self.futureLimit)", "-d", output.path] + inputs,
                             cwd: sandbox, outputLimit: 16_384)
        let candidate = Snapshot(version: version, root: destination)
        guard Self.probes.allSatisfy({ candidate.rules($0) != nil }),
              candidate.rules("Etc/UTC")?.value(at: Date(timeIntervalSince1970: 0))?.offset == 0 else {
            throw UpdateError.validate
        }
        let sample = Date(timeIntervalSince1970: 1_735_689_600) // 2025-01-01
        guard candidate.rules("Europe/Moscow")?.covers(sample, through: sample, includeDST: true) == true else {
            throw UpdateError.validate
        }
        try versionData.write(to: destination.appendingPathComponent("version"), options: .atomic)
        // The manifest is the commit point. An interrupted or failed update leaves its prior value intact.
        try JSONEncoder().encode(Manifest(id: id, version: version)).write(to: manifestURL, options: .atomic)
        activated = true
        // Keep only this revision and the most recent prior snapshot. If pruning fails, the active revision is unaffected.
        let previous = (try? fm.contentsOfDirectory(at: versionsURL, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])) ?? []
        let stale = previous.filter { $0.lastPathComponent != id.uuidString && UUID(uuidString: $0.lastPathComponent) != nil }
            .sorted { ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) >
                      ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
        for item in stale.dropFirst() { try? fm.removeItem(at: item) }
        return version
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func process(_ executable: URL, _ arguments: [String], cwd: URL, outputLimit: Int) throws -> Data {
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = executable
        proc.arguments = arguments
        proc.currentDirectoryURL = cwd
        proc.environment = ["PATH": "/usr/bin:/bin:/usr/sbin", "LC_ALL": "C", "TZ": "UTC"]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        try? pipe.fileHandleForWriting.close()
        defer { try? pipe.fileHandleForReading.close() }
        var data = Data()
        while let chunk = try pipe.fileHandleForReading.read(upToCount: 65_536), !chunk.isEmpty {
            guard data.count + chunk.count <= outputLimit else {
                if proc.isRunning { proc.terminate() }
                proc.waitUntilExit()
                throw UpdateError.archive
            }
            data.append(chunk)
        }
        proc.waitUntilExit()
        guard proc.terminationReason == .exit, proc.terminationStatus == 0 else { throw UpdateError.compile }
        return data
    }

    static func parseVersion(_ data: Data) -> String? {
        guard (5...9).contains(data.count), let string = String(data: data, encoding: .ascii) else { return nil }
        let trimmed = string.trimmingCharacters(in: .newlines)
        let bytes = Array(trimmed.utf8)
        guard (5...7).contains(bytes.count), bytes.prefix(4).allSatisfy({ (48...57).contains($0) }),
              bytes.dropFirst(4).allSatisfy({ (97...122).contains($0) }) else { return nil }
        return trimmed
    }

    static func safeZoneName(_ name: String) -> Bool {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        return name.utf8.count <= 120 && (1...4).contains(parts.count) &&
            parts.allSatisfy { !($0.isEmpty || $0 == "." || $0 == ".." || $0.hasPrefix("-")) && $0.utf8.allSatisfy {
                (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [45, 95, 43].contains($0)
            } }
    }

    static func validateSource(_ data: Data) -> Bool {
        guard let source = String(data: data, encoding: .utf8), !source.contains("\0") else { return false }
        for line in source.split(whereSeparator: \.isNewline) {
            let code = line.prefix(while: { $0 != "#" })
            let fields = code.split(whereSeparator: \.isWhitespace)
            guard let first = fields.first else { continue }
            switch first {
            case "Zone":
                guard fields.count >= 5, safeZoneName(String(fields[1])) else { return false }
            case "Link":
                guard fields.count == 3, safeZoneName(String(fields[1])), safeZoneName(String(fields[2])) else { return false }
            case "Rule":
                guard fields.count == 10 else { return false }
            default:
                // The only permitted unnamed line is a Zone continuation beginning with an offset.
                guard line.first?.isWhitespace == true, fields.count >= 3, let firstByte = first.utf8.first,
                      firstByte == 45 || firstByte == 43 || (48...57).contains(firstByte) else { return false }
            }
        }
        return true
    }

    static func tarMembers(_ tar: Data) throws -> [String: Data] {
        guard tar.count <= archiveLimit, tar.count % 512 == 0 else { throw UpdateError.archive }
        let allowed = Set(Self.files)
        var files: [String: Data] = [:]
        var position = 0
        while position + 512 <= tar.count {
            let header = Array(tar[position..<(position + 512)])
            if header.allSatisfy({ $0 == 0 }) {
                guard tar[position...].allSatisfy({ $0 == 0 }), Set(files.keys) == allowed else { throw UpdateError.archive }
                return files
            }
            func octal(_ range: Range<Int>) -> Int? {
                let digits = header[range].drop(while: { $0 == 32 }).prefix(while: { $0 != 0 && $0 != 32 })
                guard !digits.isEmpty, digits.allSatisfy({ (48...55).contains($0) }) else { return nil }
                return Int(String(decoding: digits, as: UTF8.self), radix: 8)
            }
            let sum = header.enumerated().reduce(0) { $0 + (($1.offset >= 148 && $1.offset < 156) ? 32 : Int($1.element)) }
            guard octal(148..<156) == sum, let size = octal(124..<136), (0...archiveLimit).contains(size)
            else { throw UpdateError.archive }
            let start = position + 512
            let next = start + (size + 511) / 512 * 512
            guard next <= tar.count else { throw UpdateError.archive }
            let name = String(decoding: header[..<100].prefix(while: { $0 != 0 }), as: UTF8.self)
            if allowed.contains(name) {
                guard (header[156] == 0 || header[156] == 48),
                      header[345..<500].allSatisfy({ $0 == 0 }), size > 0, files[name] == nil else { throw UpdateError.archive }
                files[name] = tar.subdata(in: start..<(start + size))
            }
            position = next
        }
        throw UpdateError.archive
    }
}

/// Bounded, read-only TZif v2/v3/v4 reader for the zic-produced 64-bit block.
struct TZifRules: Sendable {
    enum Invalid: Error { case format }
    struct Value: Sendable {
        let offset: Int
        let isDST: Bool
        let abbreviation: String
    }
    private struct Header {
        let version: UInt8
        let universal: Int, standard: Int, leaps: Int, transitions: Int, types: Int, symbols: Int
        func size(_ word: Int) -> Int {
            transitions * (word + 1) + types * 6 + symbols + leaps * (word + 4) + standard + universal
        }
    }

    private let transitions: [Int64]
    private let intervals: [Value]
    private let standardOffsets: [Int?]
    private let constantTail: Bool

    init(_ data: Data) throws {
        guard (44...262_144).contains(data.count) else { throw Invalid.format }
        let bytes = [UInt8](data)
        func number(_ at: Int, _ length: Int) -> UInt64 {
            bytes[at..<(at + length)].reduce(0) { ($0 << 8) | UInt64($1) }
        }
        func header(_ at: Int) throws -> Header {
            guard at + 44 <= bytes.count, bytes[at..<(at + 4)].elementsEqual([84, 90, 105, 102]),
                  [50, 51, 52].contains(bytes[at + 4]) else { throw Invalid.format }
            let values = stride(from: at + 20, through: at + 40, by: 4).map { Int(number($0, 4)) }
            guard (0...10_000).contains(values[3]), (1...256).contains(values[4]), (1...65_536).contains(values[5]),
                  values[2] == 0, [0, values[4]].contains(values[0]), [0, values[4]].contains(values[1]) else {
                throw Invalid.format
            }
            return Header(version: bytes[at + 4], universal: values[0], standard: values[1], leaps: values[2],
                          transitions: values[3], types: values[4], symbols: values[5])
        }
        let first = try header(0)
        let h2 = 44 + first.size(4)
        let h = try header(h2)
        let start = h2 + 44
        let end = start + h.size(8)
        guard h.version == first.version, end + 2 <= bytes.count, bytes[end] == 10, bytes.last == 10 else {
            throw Invalid.format
        }
        let tail = String(decoding: bytes[(end + 1)..<(bytes.count - 1)], as: UTF8.self)
        guard !tail.contains("\n") else { throw Invalid.format }
        constantTail = tail.range(of: #"^(?:[A-Za-z]{3,}|<[A-Za-z0-9+\-]{3,}>)[+\-]?\d{1,3}(?::\d{2}){0,2}$"#,
                                    options: .regularExpression) != nil
        var moments: [Int64] = []
        moments.reserveCapacity(h.transitions)
        for i in 0..<h.transitions {
            let time = Int64(bitPattern: number(start + 8 * i, 8))
            guard moments.last.map({ $0 < time }) ?? true else { throw Invalid.format }
            moments.append(time)
        }
        let references = start + h.transitions * 8
        let values = references + h.transitions
        let names = values + h.types * 6
        let nameEnd = names + h.symbols
        var types: [Value] = []
        for i in 0..<h.types {
            let p = values + i * 6
            let offset = Int(Int32(bitPattern: UInt32(number(p, 4))))
            let name = names + Int(bytes[p + 5])
            guard (-86_400...93_600).contains(offset), bytes[p + 4] < 2, name < nameEnd,
                  let mark = bytes[name..<nameEnd].firstIndex(of: 0), mark - name <= 32 else { throw Invalid.format }
            let abbreviation = String(decoding: bytes[name..<mark], as: UTF8.self)
            types.append(Value(offset: offset, isDST: bytes[p + 4] == 1, abbreviation: abbreviation))
        }
        // TZif mandates local time type 0 for dates before the first transition.
        var periods = [types[0]]
        for code in bytes[references..<values] {
            guard Int(code) < types.count else { throw Invalid.format }
            periods.append(types[Int(code)])
        }
        transitions = moments
        intervals = periods
        var previous: Int?
        var standards: [Int?] = []
        for period in periods {
            if !period.isDST { previous = period.offset }
            standards.append(previous)
        }
        var following: Int?
        for i in periods.indices.reversed() {
            if !periods[i].isDST { following = periods[i].offset }
            // TZif stores total offsets but not the standard component of a DST type.
            // If neighboring standard periods disagree, do not invent a base offset.
            else if standards[i] == nil || following == nil || standards[i] != following { standards[i] = nil }
        }
        standardOffsets = standards
    }

    private func index(_ time: Double) -> Int {
        var low = 0, high = transitions.count
        while low < high {
            let mid = low + (high - low) / 2
            if Double(transitions[mid]) <= time { low = mid + 1 } else { high = mid }
        }
        return low
    }

    func covers(_ begin: Date, through end: Date, includeDST: Bool) -> Bool {
        let lo = begin.timeIntervalSince1970, hi = end.timeIntervalSince1970
        guard lo.isFinite, hi.isFinite, lo <= hi,
              constantTail || transitions.last.map({ hi <= Double($0) }) == true else { return false }
        return includeDST || standardOffsets[index(lo)...index(hi)].allSatisfy { $0 != nil }
    }

    func value(at instant: Date, includeDST: Bool = true) -> Value? {
        guard covers(instant, through: instant, includeDST: includeDST) else { return nil }
        let i = index(instant.timeIntervalSince1970)
        if includeDST { return intervals[i] }
        guard let standard = standardOffsets[i] else { return nil }
        return Value(offset: standard, isDST: false, abbreviation: "")
    }
}
