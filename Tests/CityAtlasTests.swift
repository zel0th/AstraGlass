import Foundation

@main
struct CityAtlasTests {
    static func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw NSError(domain: "CityAtlasTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }
    static func offset(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0,
                       zone: String, includeDST: Bool? = nil) throws -> [CivilTimeMatch] {
        try CivilTimeResolver.matches(ChartInput(year: year, month: month, day: day, hour: hour, minute: minute,
                                                  accountsForDaylightSavingTime: includeDST), timeZoneIdentifier: zone)
    }
    /// Small local USTAR archive. No network request is needed to exercise the update.
    static func makeArchive(root: URL, version: String, moscow: String, unsafe: Bool = false) throws -> Data {
        var tar = Data()
        let members = [
            ("version", version + "\n"),
            ("africa", "# Africa\n"), ("antarctica", "# Antarctica\n"), ("asia", "Zone Asia/Kathmandu 5:45 - NPT\n"),
            ("australasia", "Zone Australia/Lord_Howe 10:30 - LHT\n"),
            ("europe", "Zone Europe/Moscow " + moscow + " - TST\nZone Europe/Berlin 1:00 - CET\n" +
                (unsafe ? "Link Europe/Moscow ../../escape\n" : "Link Europe/Moscow Test/Legacy\n")),
            ("northamerica", "Zone America/New_York -5:00 - EST\n"), ("southamerica", "# South America\n"),
            ("etcetera", "Zone Etc/UTC 0 - UTC\n"), ("factory", "# Factory\n"), ("backward", "# Backward\n"),
            ("../../not-extracted", "does not leave the in-memory parser\n")
        ]
        for (name, value) in members {
            let bytes = Data(value.utf8)
            var header = [UInt8](repeating: 0, count: 512)
            func write(_ value: String, at: Int) { header.replaceSubrange(at..<(at + value.utf8.count), with: value.utf8) }
            write(name, at: 0)
            write("0000644", at: 100)
            write("0000000", at: 108)
            write("0000000", at: 116)
            write(String(format: "%011o", bytes.count), at: 124)
            write("00000000000", at: 136)
            write("        ", at: 148)
            write("0", at: 156)
            write("ustar\0" + "00", at: 257)
            let sum = header.reduce(0) { $0 + Int($1) }
            write(String(format: "%06o", sum) + "\0 ", at: 148)
            tar.append(contentsOf: header)
            tar.append(bytes)
            tar.append(contentsOf: [UInt8](repeating: 0, count: (512 - bytes.count % 512) % 512))
        }
        tar.append(contentsOf: [UInt8](repeating: 0, count: 1024))
        let file = root.appendingPathComponent("fixture.tar")
        try tar.write(to: file)
        let proc = Process(), out = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        proc.arguments = ["-n", "-c", file.path]
        proc.standardOutput = out
        try proc.run()
        try? out.fileHandleForWriting.close()
        let compressed = out.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        try require(proc.terminationStatus == 0, "Fixture gzip")
        return compressed
    }

    static func historyCases() throws -> Int {
        let env = ProcessInfo.processInfo.environment
        guard let zic = env["ASTRAGLASS_TEST_ZIC"] else { return 0 }
        try require(FileManager.default.isExecutableFile(atPath: zic), "IANA test compiler missing")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundled = env["ASTRAGLASS_TEST_TZ_BUNDLE"].map { URL(fileURLWithPath: $0) }
        let store = TimeZoneHistory(storage: root.appendingPathComponent("store"), bundled: bundled, compiler: URL(fileURLWithPath: zic))
        let input = ChartInput(year: 2026, month: 7, day: 1, utcOffset: 3, timeZoneIdentifier: "Europe/Moscow", usesAutomaticTimeZone: true)

        var extra = 0
        if let bundled {
            let old = try CivilTimeResolver.matches(ChartInput(year: 1985, month: 7, day: 1), timeZoneIdentifier: "Europe/Moscow", history: store)
            let future = try CivilTimeResolver.matches(ChartInput(year: 2399, month: 7, day: 1), timeZoneIdentifier: "America/New_York", history: store)
            let installedVersion = try String(contentsOf: bundled.appendingPathComponent("version"), encoding: .utf8).trimmingCharacters(in: .newlines)
            try require(old.first?.utcOffset == 4 && old.first?.dataVersion == installedVersion &&
                        future.first?.utcOffset == -4 && future.first?.dataVersion == installedVersion,
                        "Bundled IANA rules resolve historical and explicit future transitions")
            extra += 1
        }
        if let archive = env["ASTRAGLASS_TEST_TZ_ARCHIVE"] {
            let actual = try Data(contentsOf: URL(fileURLWithPath: archive))
            let clean = TimeZoneHistory(storage: root.appendingPathComponent("upstream"), bundled: nil, compiler: store.compiler)
            let installedVersion = try clean.installArchive(actual)
            let current = try CivilTimeResolver.matches(input, timeZoneIdentifier: "Europe/Moscow", history: clean)
            try require(current.first?.utcOffset == 3 && current.first?.dataVersion == installedVersion,
                        "Official IANA source rules install and are used from a fresh cache")
            extra += 1
        }
        let archive = try makeArchive(root: root, version: "2030x", moscow: "5:45")
        let installed = try store.installArchive(archive)
        let resolved = try CivilTimeResolver.matches(input, timeZoneIdentifier: "Europe/Moscow", history: store)
        try require(installed == "2030x" && resolved.first?.utcOffset == 5.75 && resolved.first?.dataVersion == "2030x",
                    "New rules override system offsets and the bundled version")
        let alias = try CivilTimeResolver.matches(input, timeZoneIdentifier: "Test/Legacy", history: store)
        try require(alias.first?.utcOffset == 5.75, "IANA backward alias works even without a macOS equivalent")
        try require(input.utcOffset == 3 && !FileManager.default.fileExists(atPath: root.appendingPathComponent("not-extracted").path),
                    "Updating does not change saved input or extract arbitrary archive paths")
        let stale = try makeArchive(root: root, version: "2029x", moscow: "7:00")
        let skipped = try store.installArchive(stale)
        try require(skipped == "2030x", "An older upstream version does not replace newer rules")
        do {
            _ = try store.installArchive(makeArchive(root: root, version: "2031x", moscow: "7:00", unsafe: true))
            throw NSError(domain: "Unsafe source accepted", code: 1)
        } catch TimeZoneHistory.UpdateError.source { }
        try require(store.version == "2030x", "Rejected update keeps last known good rules")
        do {
            _ = try TZifRules(Data(repeating: 0, count: 44))
            throw NSError(domain: "Invalid TZif accepted", code: 1)
        } catch TZifRules.Invalid.format { }
        let removed = root.appendingPathComponent("empty")
        let emptyStore = TimeZoneHistory(storage: removed, bundled: nil, compiler: store.compiler)
        let fallback = try CivilTimeResolver.matches(input, timeZoneIdentifier: "Europe/Moscow", history: emptyStore)
        try require(fallback.first?.utcOffset == 3 && fallback.first?.dataVersion == nil, "Missing local rules fallback to macOS")
        return 8 + extra
    }

    static func main() throws {
        let root = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath
        let atlas = CityAtlas(url: URL(fileURLWithPath: root).appendingPathComponent("Upstream/Astrolog/atlas.as"))
        try require(atlas.cities.count == 33702, "Expected complete bundled atlas")
        let moscow = atlas.search("Москва").first { $0.region == "RU" }
        try require(moscow?.name == "Moscow", "Russian Moscow alias")
        try require(moscow?.timeZoneIdentifier == "Europe/Moscow", "Inherited time zone")
        try require(abs((moscow?.longitude ?? 0) - 37.6178) < 0.00001, "West-positive atlas converted to east-positive")
        try require(atlas.search("mOsCoW").contains { $0.region == "RU" }, "Case insensitive search")
        try require(atlas.search("Москва RU").first?.region == "RU", "City and country tokens")
        try require(atlas.search("").count == 8, "Empty dropdown shows a bounded city list")
        try require(atlas.search("Moscow").first { $0.region == "id" }?.regionLabel == "US-ID", "US state distinguishes same-name cities")
        try require(atlas.search("Petersburg", limit: 2).count <= 2, "Search result limit")
        try require(atlas.city(id: moscow?.id) == moscow, "Stable city identity")
        let parsed = CityAtlas.parse("; comment\n-YY 2\n-1.5\t42.5\tAD\tAndorra\tEurope/Andorra\n-1.6\t42.6\tAD\tOther\n")
        try require(parsed.count == 2 && parsed[1].timeZoneIdentifier == "Europe/Andorra", "Parser timezone continuation")
        let nyWinter = try offset(2020, 1, 1, zone: "America/New_York").first!
        let nySummer = try offset(2020, 7, 1, zone: "America/New_York").first!
        try require(nyWinter.utcOffset == -5 && !nyWinter.isDaylightSavingTime, "NY standard time")
        try require(nySummer.utcOffset == -4 && nySummer.isDaylightSavingTime, "NY daylight time")
        let oldMoscowWinter = try offset(2010, 1, 1, zone: "Europe/Moscow").first!
        let oldMoscowSummer = try offset(2010, 7, 1, zone: "Europe/Moscow").first!
        try require(oldMoscowWinter.utcOffset == 3 && oldMoscowSummer.utcOffset == 4, "Moscow historical seasonal change")
        let moscow2012 = try offset(2012, 1, 1, zone: "Europe/Moscow").first!
        try require(moscow2012.utcOffset == 4, "Moscow 2012 permanent UTC+4")
        let modernMoscow = try offset(2020, 7, 1, zone: "Europe/Moscow").first!
        try require(modernMoscow.utcOffset == 3, "Moscow modern UTC+3")
        let sovietWinter = try offset(1985, 1, 26, zone: "Europe/Moscow").first!
        let sovietSummer = try offset(1985, 7, 1, zone: "Europe/Moscow").first!
        try require(sovietWinter.utcOffset == 3 && !sovietWinter.isDaylightSavingTime &&
                    sovietSummer.utcOffset == 4 && sovietSummer.isDaylightSavingTime, "1985 Moscow winter and summer use different UTC offsets")
        let sovietStandard = try offset(1985, 7, 1, zone: "Europe/Moscow", includeDST: false).first!
        try require(sovietStandard.utcOffset == 3 && !sovietStandard.isDaylightSavingTime &&
                    sovietStandard.date.timeIntervalSince(sovietSummer.date) == 3600, "Ignoring DST uses the historical base offset")
        let currentStandard = try offset(2020, 7, 1, zone: "Europe/Moscow", includeDST: false).first!
        let russia2012Standard = try offset(2012, 1, 1, zone: "Europe/Moscow", includeDST: false).first!
        try require(currentStandard.utcOffset == 3 && russia2012Standard.utcOffset == 4, "Ignoring DST keeps permanent changes to the base offsets")
        let politicalFold = try offset(2014, 10, 26, 1, 30, zone: "Europe/Moscow", includeDST: false)
        try require(politicalFold.map(\.utcOffset) == [4, 3], "Ignoring DST keeps non-seasonal folds")
        let standardFold = try offset(2020, 11, 1, 1, 30, zone: "America/New_York", includeDST: false)
        let standardGap = try offset(2020, 3, 8, 2, 30, zone: "America/New_York", includeDST: false)
        try require(standardFold.map(\.utcOffset) == [-5] && standardGap.map(\.utcOffset) == [-5], "Ignoring DST removes seasonal gaps and folds")
        let halfHourDST = try offset(2020, 1, 1, zone: "Australia/Lord_Howe").first!
        let halfHourStandard = try offset(2020, 1, 1, zone: "Australia/Lord_Howe", includeDST: false).first!
        try require(halfHourDST.utcOffset == 11 && halfHourStandard.utcOffset == 10.5, "Supports non-hour DST")
        let fold = try offset(2020, 11, 1, 1, 30, zone: "America/New_York")
        try require(fold.count == 2 && fold.map(\.utcOffset) == [-4, -5], "Fall-back exposes both occurrences")
        try require(fold[1].date.timeIntervalSince(fold[0].date) == 3600, "Fold instant separation")
        do { _ = try offset(2020, 3, 8, 2, 30, zone: "America/New_York"); throw NSError(domain: "Gap accepted", code: 1) }
        catch CivilTimeError.nonexistentTime { }
        do { _ = try offset(2011, 12, 30, zone: "Pacific/Apia"); throw NSError(domain: "Skipped date accepted", code: 1) }
        catch CivilTimeError.nonexistentTime { }
        do { _ = try offset(2021, 2, 29, zone: "Europe/Moscow"); throw NSError(domain: "Invalid date accepted", code: 1) }
        catch CivilTimeError.invalidDate { }
        do { _ = try offset(1500, 1, 1, zone: "Europe/Moscow"); throw NSError(domain: "Julian date accepted", code: 1) }
        catch CivilTimeError.unsupportedCalendar { }
        do { _ = try offset(2020, 1, 1, zone: "No/SuchZone"); throw NSError(domain: "Unknown zone accepted", code: 1) }
        catch CivilTimeError.unknownTimeZone { }
        let savedFold = ChartInput(year: 2020, month: 11, day: 1, hour: 1, minute: 30,
                                   utcOffset: -5, timeZoneIdentifier: "America/New_York",
                                   cityID: "test-new-york", usesAutomaticTimeZone: true)
        let restored = try JSONDecoder().decode(ChartInput.self, from: JSONEncoder().encode(savedFold))
        let restoredMatches = try CivilTimeResolver.matches(restored, timeZoneIdentifier: restored.timeZoneIdentifier!)
        try require(restored.usesAutomaticTimeZone == true && restoredMatches.firstIndex { $0.utcOffset == restored.utcOffset } == 1,
                    "Saved fold preserves explicitly chosen second occurrence")
        var standardSaved = savedFold
        standardSaved.accountsForDaylightSavingTime = false
        let restoredStandard = try JSONDecoder().decode(ChartInput.self, from: JSONEncoder().encode(standardSaved))
        let restoredStandardMatches = try CivilTimeResolver.matches(restoredStandard, timeZoneIdentifier: restoredStandard.timeZoneIdentifier!)
        try require(restoredStandard.accountsForDaylightSavingTime == false && restoredStandardMatches.count == 1 &&
                    restoredStandardMatches[0].utcOffset == restoredStandard.utcOffset, "Persist explicit DST policy and resolved offset")
        let oldJSON = "{\"year\":2000,\"month\":1,\"day\":1,\"hour\":12,\"minute\":0,\"utcOffset\":3,\"longitude\":37.6173,\"latitude\":55.7558,\"houseSystem\":0,\"sidereal\":false}"
        let legacy = try JSONDecoder().decode(ChartInput.self, from: Data(oldJSON.utf8))
        try require(legacy.timeZoneIdentifier == nil && legacy.cityID == nil && legacy.usesAutomaticTimeZone == nil &&
                    legacy.accountsForDaylightSavingTime == nil,
                    "Older charts remain manual and decode without location metadata")
        let kathmandu = try offset(2020, 1, 1, zone: "Asia/Kathmandu").first!
        try require(kathmandu.utcOffset == 5.75 && kathmandu.offsetLabel == "UTC+05:45", "Quarter-hour offset")
        let oldMoscow = try offset(1900, 1, 1, zone: "Europe/Moscow").first!
        try require(abs(oldMoscow.utcOffset * 3600 - 9017) < 0.001, "Historical second-level offset retained")
        let historyPassed = try historyCases()
        print("{\"suite\":\"city-atlas\",\"passed\":\(34 + historyPassed),\"ianaChecks\":\(historyPassed),\"atlasCities\":\(atlas.cities.count)}")
    }
}
