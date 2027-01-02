import Foundation
import AppKit
import SwiftUI

private struct WorkspaceTestFailure: Error, CustomStringConvertible {
    let description: String
}

@main @MainActor
struct WorkspaceTests {
    static func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw WorkspaceTestFailure(description: message) }
    }

    static func waitUntilFinished(_ running: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while running() {
            guard Date() < deadline else { throw WorkspaceTestFailure(description: "Workspace operation timed out") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    static func checkCompactEditor(engine: AstrologEngine, folder: URL) throws {
        // Hosted production editor, synthetic workspace only; the user’s data
        // and running app are never accessed.
        _ = NSApplication.shared
        let model = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("compact-editor.json"))
        for secondary in [false, true] {
            let host = NSHostingController(rootView: ChartEditor(model: model, secondary: secondary))
            let size = host.sizeThatFits(in: CGSize(width: 880, height: 440))
            try require(size.width <= 880.5 && size.height <= 440.5 && size.height >= 420,
                        "Chart editor must fit a compact height without forcing the old 760-point sheet")
        }
    }

    static func checkPlaybackAndCalendar(engine: AstrologEngine, folder: URL) async throws {
        let oldStep = UserDefaults.standard.object(forKey: "chartTimeStep")
        let oldSpeed = UserDefaults.standard.object(forKey: "chartAnimationSpeed")
        defer {
            UserDefaults.standard.set(oldStep, forKey: "chartTimeStep")
            UserDefaults.standard.set(oldSpeed, forKey: "chartAnimationSpeed")
        }
        let model = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("playback/charts.json"))
        model.timeStep = .hour
        model.animationSpeed = .fast
        model.input = ChartInput(year: 2020, month: 11, day: 1, hour: 1, minute: 30, utcOffset: -4,
                                 timeZoneIdentifier: "America/New_York", usesAutomaticTimeZone: true)
        model.calculate()
        try await waitUntilFinished { model.isCalculating }
        let start = model.input
        let startJD = model.snapshot?.julianDay
        try require(model.chartInspectorSummary?.input == start && model.chartInspectorSummary?.julianDay == startJD
                    && startJD != nil, "Initial inspector metadata must match its frame")
        model.startTimeAnimation(direction: 1)
        try require(model.isAnimatingTime && model.snapshot != nil, "Playback keeps the prior real frame visible")
        let deadline = Date().addingTimeInterval(8)
        while model.input == start && Date() < deadline {
            try require(model.snapshot != nil, "Playback must not clear the visible frame")
            try require(model.chartInspectorSummary?.input == start && model.chartInspectorSummary?.julianDay == startJD,
                        "In-flight playback must keep prior inspector coordinates with their prior date")
            try await Task.sleep(for: .milliseconds(20))
        }
        model.pauseTimeAnimation()
        let paused = model.input
        let expected = try ChartTimeNavigation.advance(start, step: .hour, direction: 1)
        try require(paused == expected && paused.utcOffset == -5 && paused.hour == 1, "Playback visits repeated DST occurrence")
        let real = try await engine.calculate(paused, preferences: model.preferences)
        try require(model.snapshot?.julianDay == real.julianDay, "Visible frame matches displayed civil time")
        try require(model.chartInspectorSummary?.input == paused && model.chartInspectorSummary?.julianDay == real.julianDay,
                    "Inspector date and positions must switch together with a completed animation frame")
        try await Task.sleep(for: .milliseconds(500))
        try require(model.input == paused && !model.isAnimatingTime, "Pause prevents late publication")
        model.startTimeAnimation(direction: -1)
        model.section = .savedCharts
        try await Task.sleep(for: .milliseconds(500))
        try require(model.input == paused && !model.isAnimatingTime, "Leaving the chart stops playback")
        let first = try ChartTimeNavigation.instant(start)
        let second = try ChartTimeNavigation.instant(paused)
        let entries = [TransitCalendar.Entry(uid: "fold-a@fixture", date: first,
                       summary: "Длинное описание " + String(repeating: "Событие,; ", count: 10), description: "Line 1\nLine 2"),
                       TransitCalendar.Entry(uid: "fold-b@fixture", date: second, summary: "Fold B", description: "Fixture")]
        let calendar = String(decoding: TransitCalendar.render(entries, generatedAt: Date(timeIntervalSince1970: 0)), as: UTF8.self)
        try require(calendar.contains("DTSTART:20201101T053000Z") && calendar.contains("DTSTART:20201101T063000Z"),
                    "ICS distinguishes repeated local-time instants in UTC")
        try require(calendar.contains("Line 1\\nLine 2") && calendar.contains("BEGIN:VCALENDAR") && calendar.contains("END:VCALENDAR"),
                    "Calendar escapes text and emits complete envelope")
        try require(calendar.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 } &&
                    calendar.contains("\r\n ") && calendar.contains("\\,\\;"),
                    "Calendar folds UTF-8 at RFC byte boundaries and escapes commas/semicolons")
        let catalog = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("catalog/charts.json"))
        catalog.creatingChart = true
        try catalog.commitEditorChart(SavedChart(title: "Fixture A", place: "Test", input: start), secondary: false)
        let a = catalog.savedCharts[0]
        catalog.creatingChart = true
        try catalog.commitEditorChart(SavedChart(title: "Fixture B", place: "Test", input: paused), secondary: false)
        let b = catalog.savedCharts.first { $0.id != a.id }!
        catalog.setChartMetadata(a, category: .person, favorite: true)
        catalog.setChartMetadata(b, category: .event, favorite: false)
        let saved = catalog.savedCharts
        let pickedA = saved.first { $0.id == a.id }!, pickedB = saved.first { $0.id == b.id }!
        try require(pickedA.isFavorite && pickedA.category == .person && pickedB.category == .event,
                    "Catalog favorites and categories persist separately from chart data")
        catalog.compareStoredCharts(primary: pickedA, secondary: pickedB)
        try await waitUntilFinished { catalog.isCalculating || catalog.reportIsRunning }
        try require(catalog.input == start && catalog.secondaryInput == paused && catalog.comparison?.transit == false,
                    "Catalog comparison uses the selected directed primary and secondary")
        catalog.timeStep = .hour; catalog.animationSpeed = .fast
        catalog.startTimeAnimation(direction: 1)
        let comparisonDeadline = Date().addingTimeInterval(10)
        while catalog.secondaryInput == paused && Date() < comparisonDeadline {
            try require(catalog.comparison != nil, "Biwheel stays visible during playback")
            try await Task.sleep(for: .milliseconds(20))
        }
        catalog.pauseTimeAnimation()
        try require(catalog.input == start && catalog.secondaryInput != paused && catalog.savedCharts == saved,
                    "Comparison playback never mutates the selected primary or saved records")
        let reopened = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("catalog/charts.json"))
        try require(reopened.savedCharts == saved, "Catalog and saved inputs survive relaunch")
    }

    static func checkTimeNavigation(engine: AstrologEngine, folder: URL) async throws {
        let oldStep = UserDefaults.standard.object(forKey: "chartTimeStep")
        defer { UserDefaults.standard.set(oldStep, forKey: "chartTimeStep") }
        let jan = ChartInput(year: 2020, month: 1, day: 31, hour: 23, minute: 59, utcOffset: 5.75)
        let leap = try ChartTimeNavigation.advance(jan, step: .month, direction: 1)
        try require(leap.month == 2 && leap.day == 29 && leap.hour == 23 && leap.utcOffset == 5.75,
                    "Month navigation clamps to leap-day and retains fixed UTC offset")
        let feb = try ChartTimeNavigation.advance(jan, step: .minute, direction: 1)
        try require(feb.month == 2 && feb.day == 1 && feb.hour == 0 && feb.minute == 0,
                    "Minute step rolls across midnight and month")
        let cutover = try ChartTimeNavigation.advance(ChartInput(year: 1582, month: 10, day: 4), step: .day, direction: 1)
        try require(cutover.day == 15, "Historical navigation matches Astrolog's Gregorian cutover")
        let spring = ChartInput(year: 2020, month: 3, day: 8, hour: 1, minute: 59, utcOffset: -5,
                                timeZoneIdentifier: "America/New_York", usesAutomaticTimeZone: true)
        let advanced = try ChartTimeNavigation.advance(spring, step: .minute, direction: 1)
        try require(advanced.hour == 3 && advanced.minute == 0 && advanced.utcOffset == -4,
                    "Minute navigation skips nonexistent DST clock times")
        let fold = ChartInput(year: 2020, month: 11, day: 1, hour: 1, minute: 30, utcOffset: -4,
                              timeZoneIdentifier: "America/New_York", usesAutomaticTimeZone: true)
        let repeated = try ChartTimeNavigation.advance(fold, step: .hour, direction: 1)
        try require(repeated.hour == 1 && repeated.minute == 30 && repeated.utcOffset == -5,
                    "Elapsed hour visits both repeated DST occurrences")
        let reverse = try ChartTimeNavigation.advance(repeated, step: .hour, direction: -1)
        try require(reverse == fold, "Backward hour restores the first occurrence")
        let beforeGap = ChartInput(year: 2020, month: 3, day: 7, hour: 2, minute: 30, utcOffset: -5,
                                   timeZoneIdentifier: "America/New_York", usesAutomaticTimeZone: true)
        do {
            _ = try ChartTimeNavigation.advance(beforeGap, step: .day, direction: 1)
            throw WorkspaceTestFailure(description: "Nonexistent target wall time accepted")
        } catch CivilTimeError.nonexistentTime { }
        let model = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("navigation.json"))
        model.errorMessage = nil
        model.input = ChartInput(year: 2000, month: 1, day: 1, hour: 12, utcOffset: 0)
        model.secondaryInput = jan
        let original = model.input
        model.section = .transits; model.timeStep = .minute
        model.changeTime(direction: 1); model.changeTime(direction: 1)
        try require(model.input == original && model.secondaryInput.minute == 1 && model.secondaryInput.day == 1,
                    "Repeated transit keystrokes only change the second chart")
        try await waitUntilFinished { model.reportIsRunning }
        let expected = try await engine.calculate(model.secondaryInput)
        try require(model.comparison?.secondary.julianDay == expected.julianDay,
                    "Rapid steps may not publish a stale transit result")
        model.showEditor = true
        let before = model.secondaryInput
        model.changeTime(direction: -1)
        try require(model.secondaryInput == before, "Time navigation disabled during editor input")
        model.showEditor = false
        model.section = .chart; model.timeStep = .hour
        model.changeTime(direction: 1)
        try await waitUntilFinished { model.isCalculating }
        try require(model.input.hour == original.hour + 1 && model.secondaryInput == before,
                    "Natal navigation affects only the primary chart")
        try require(ChartTimeStep(rawValue: UserDefaults.standard.string(forKey: "chartTimeStep") ?? "") == .hour,
                    "Time step is restored from preferences")
    }

    static func checkTransitTimeline(engine: AstrologEngine, folder: URL) async throws {
        let model = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("timeline.json"))
        model.errorMessage = nil; model.section = .transits
        model.input = ChartInput(year: 2000, month: 1, day: 1, hour: 12, utcOffset: 0)
        model.secondaryInput = ChartInput(year: 2000, month: 1, day: 15, utcOffset: 0)
        model.preferences = ChartPreferences(enabledObjects: [1, 2], enabledAspects: [1])
        try await waitUntilFinished { model.isCalculating }
        let original = model.input
        model.loadTransitTimeline()
        let deadline = Date().addingTimeInterval(90)
        while model.timelineIsRunning {
            guard Date() < deadline else { throw WorkspaceTestFailure(description: "Monthly event search timed out") }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard let events = model.transitEvents, let event = events.first(where: { $0.primaryID == 1 && $0.transitID == 2 })
        else { throw WorkspaceTestFailure(description: "No genuine transit Moon/natal Sun conjunction found: \(model.errorMessage ?? "unknown error")") }
        try require(events.allSatisfy { $0.aspectID == 1 && [1, 2].contains($0.primaryID) && [1, 2].contains($0.transitID) && $0.localInput.month == 1 },
                    "Timeline only shows selected real bodies, aspects and civil month")
        model.jumpToTransit(event)
        try await waitUntilFinished { model.jumpIsRunning || model.reportIsRunning }
        guard let comparison = model.comparison, let aspect = comparison.aspects.first(where: {
            $0.first == event.primaryID && $0.second == event.transitID && $0.kind == event.aspectID
        }) else { throw WorkspaceTestFailure(description: "No confirmed comparison after transit jump: \(model.errorMessage ?? "unknown error")") }
        try require(abs(aspect.orb) < 0.02 && model.input == original,
                    "Nearest minute must refine the actual Astrolog crossing without editing natal data")
        try require(model.comparisonAspect?.id == aspect.id, "Jump selects the directed aspect in the wheel")
        model.loadTransitTimeline()
        model.secondaryInput.month = 2
        try await Task.sleep(for: .milliseconds(200))
        try require(model.transitEvents == nil && !model.timelineIsRunning,
                    "Changing month cancels pending results before publication")
        model.preferences = .defaults
        try await waitUntilFinished { model.isCalculating }
    }

    static func checkMoscowFold(engine: AstrologEngine, root: URL, databaseURL: URL) async throws {
        let atlas = CityAtlas(url: root.appendingPathComponent("Upstream/Astrolog/atlas.as"))
        guard let city = atlas.search("Moscow").first(where: { $0.region == "RU" }) else {
            throw WorkspaceTestFailure(description: "Missing Moscow atlas entry")
        }
        var input = ChartInput(year: 2014, month: 10, day: 26, hour: 1, minute: 30,
                               longitude: city.longitude, latitude: city.latitude,
                               timeZoneIdentifier: city.timeZoneIdentifier, cityID: city.id, usesAutomaticTimeZone: true)
        let matches = try CivilTimeResolver.matches(input, timeZoneIdentifier: city.timeZoneIdentifier)
        try require(matches.map(\.utcOffset) == [4, 3], "Moscow must offer UTC+04:00 before UTC+03:00")
        try require(matches[1].date.timeIntervalSince(matches[0].date) == 3600, "Moscow occurrences must be an hour apart")

        let writer = WorkspaceModel(engine: engine, databaseURL: databaseURL)
        for match in matches {
            input.utcOffset = match.utcOffset
            writer.newChart()
            try writer.commitEditorChart(SavedChart(title: "Moscow", place: city.label, input: input), secondary: false)
            try await waitUntilFinished { writer.isCalculating }
        }

        let reader = WorkspaceModel(engine: engine, databaseURL: databaseURL)
        guard reader.savedCharts.count == 2,
              let first = reader.savedCharts.first(where: { $0.chart.input.utcOffset == 4 }),
              let second = reader.savedCharts.first(where: { $0.chart.input.utcOffset == 3 }) else {
            throw WorkspaceTestFailure(description: "Both Moscow occurrences must survive a relaunch as distinct records")
        }
        reader.openStoredChart(first)
        reader.openStoredChart(second, secondary: true)
        try await waitUntilFinished { reader.isCalculating }
        try require(reader.input == first.chart.input && reader.secondaryInput == second.chart.input
                    && reader.dateSummary == "26.10.2014 · 01:30 · UTC+04:00"
                    && reader.secondaryDateSummary == "26.10.2014 · 01:30 · UTC+03:00",
                    "Reopened Moscow charts must show the saved occurrences")
        for (restored, match) in zip([reader.input, reader.secondaryInput], matches) {
            input.utcOffset = match.utcOffset
            try require(restored == input, "The atlas city, automatic zone and entire input must round-trip")
        }
        for transit in [false, true] {
            reader.runComparison(transit: transit)
            try await waitUntilFinished { reader.reportIsRunning }
            guard let result = reader.comparison, result.transit == transit, !result.aspects.isEmpty else {
                throw WorkspaceTestFailure(description: "Missing Moscow comparison")
            }
            for (snapshot, match) in zip([result.primary, result.secondary], matches) {
                let expectedJulianDay = 2440587.5 + match.date.timeIntervalSince1970 / 86400
                try require(abs(snapshot.julianDay - expectedJulianDay) < 0.000001,
                            "Each ring must use its own saved instant in synastry and transits")
            }
        }
    }

    static func checkAspectInspector(engine: AstrologEngine, folder: URL) async throws {
        let model = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("inspector.json"))
        model.library = nil
        model.showInspector = false
        model.newChart()
        try model.commitEditorChart(SavedChart(title: "Test", place: "Moscow", input: ChartInput()), secondary: false)
        try await waitUntilFinished { model.isCalculating }
        guard let snapshot = model.displaySnapshot, model.inspectorAspects.count > 1, let aspect = model.inspectorAspects.first else {
            throw WorkspaceTestFailure(description: "Expected the demonstration chart to have aspects")
        }
        let rows = model.inspectorAspects
        try require(model.showInspector && model.showsAspectList && model.selectedPosition == nil,
                    "Applying a new chart opens its list without a preselected planet")
        try require(rows == snapshot.aspects.sorted { abs($0.orb) < abs($1.orb) },
                    "The inspector must list every visible aspect by absolute orb")
        model.openInspectorAspect(aspect)
        try require(!model.showsAspectList && model.inspectedAspect == aspect && model.relevantPassages.isEmpty,
                    "An absent library must not prevent opening the aspect")
        model.returnToAspectList()
        try require(model.showsAspectList && model.inspectedAspect == nil && model.inspectorAspects == rows,
                    "Back must clear selection and restore the same rows")

        // Use a synthetic library. No author texts are needed in a public build.
        let angle = Int(aspect.angle.rounded())
        let pair = "aspect-pair:\(angle):\(min(aspect.first, aspect.second)):\(max(aspect.first, aspect.second))"
        let record: [String: Any] = [
            "id":"match", "title":"Проверка аспекта", "originalTitle":"Проверка аспекта", "category":"Аспекты",
            "body":"Проверка выбора правильной пары объектов в правой панели карты.",
            "source":"test.txt", "sourceTitle":"Проверка", "sourceSHA256":String(repeating:"0", count:64),
            "paragraphStart":1, "paragraphEnd":1, "headingLevel":1, "breadcrumbs":[], "keywords":[],
            "planetIDs":[aspect.first, aspect.second], "signIndices":[], "houseNumbers":[],
            "aspectAngle":angle, "bindings":[pair]]
        let index = folder.appendingPathComponent("test-library.json")
        try JSONSerialization.data(withJSONObject: ["schemaVersion":1, "sources":[], "records":[record]]).write(to: index)
        model.library = try InterpretationLibrary(url: index)
        model.openInspectorAspect(aspect)
        try require(model.relevantPassages.map(\.id) == ["match"], "The row must open its matching library passage")
        model.returnToAspectList()
        model.selectAspect(aspect)
        try require(!model.showsAspectList && model.relevantPassages.map(\.id) == ["match"],
                    "Wheel and inspector use the same selection and passages")
        model.selectAspect(rows[1])
        try require(model.relevantPassages.isEmpty, "A missing interpretation must not reuse the previous one")
        model.returnToAspectList()
        model.selectPlanet(1)
        try require(!model.showsAspectList && model.selectedPosition?.id == 1, "Planet details remain accessible")
        model.returnToAspectList()
        model.selectSign(3)
        try require(!model.showsAspectList && model.selectedSign == 3, "Sign details remain accessible")
        model.returnToAspectList()
        model.selectHouse(4)
        try require(!model.showsAspectList && model.selectedHouse == 4, "House details remain accessible")
        model.returnToAspectList()
        model.selectAspect(aspect)
        model.openStoredChart(model.savedCharts[0])
        try await waitUntilFinished { model.isCalculating }
        try require(model.showsAspectList && model.inspectorAspects == rows, "Reopening resets detail navigation")

        for transit in [false, true] {
            model.section = transit ? .transits : .relationships
            model.runComparison(transit: transit)
            try require(model.inspectorAspects.isEmpty, "Never fall back to natal rows during comparison")
            try await waitUntilFinished { model.reportIsRunning }
            guard let grid = model.comparison, let item = model.inspectorAspects.first else {
                throw WorkspaceTestFailure(description: "No comparison rows")
            }
            try require(model.showsAspectList && model.inspectorAspects == grid.aspects.sorted { abs($0.orb) < abs($1.orb) },
                        "Use the complete directed comparison grid")
            model.openInspectorAspect(item)
            try require(!model.showsAspectList && model.comparisonAspect == item && model.selectedAspect == nil,
                        "An inspector row must select the corresponding comparison line")
            model.returnToAspectList()
            try require(model.showsAspectList && model.comparisonAspect == nil, "Back restores comparison list")
        }
        model.section = .chart
        model.preferences = ChartPreferences(enabledAspects: Set(1...24))
        try await waitUntilFinished { model.isCalculating }
        try require(model.inspectorAspects.contains { ChartPreferences.minorAspectIDs.contains($0.kind) }
                    && model.inspectorAspects.count == model.displaySnapshot?.aspects.count,
                    "Include enabled minor aspects alongside major aspects")
        model.preferences = ChartPreferences(enabledObjects: [1, 2], enabledAspects: [])
        try await waitUntilFinished { model.isCalculating }
        try require(model.showsAspectList && model.inspectorAspects.isEmpty, "Respect disabled aspects")
        model.preferences = .defaults
        try await waitUntilFinished { model.isCalculating }
    }

    static func checkChartInspectorSummary(engine: AstrologEngine, folder: URL) async throws {
        // Independent expected categories, including a bad coordinate and a
        // missing cusp. House numbers must not be relabelled after filtering.
        let positions = [
            PlanetPosition(id: 1, longitude: 0, latitude: 0, speed: 1, house: 1),
            PlanetPosition(id: 2, longitude: 30, latitude: 0, speed: 1, house: 2),
            PlanetPosition(id: 3, longitude: 60, latitude: 0, speed: -1, house: 3),
            PlanetPosition(id: 4, longitude: 90, latitude: 0, speed: 1, house: 4),
            PlanetPosition(id: 5, longitude: 270, latitude: 0, speed: 1, house: 7),
            PlanetPosition(id: 6, longitude: .nan, latitude: 0, speed: 1, house: 8)
        ]
        let fixture = ChartSnapshot(engine: "Synthetic fixture", julianDay: 2451545,
                                    positions: positions, houseCusps: [0, .nan, 60],
                                    aspects: [], unavailableObjects: [6], rawReport: nil)
        let input = ChartInput()
        let summary = ChartInspectorSummaryData(input: input, place: "Test", snapshot: fixture)
        try require(summary.positions.map(\.id) == [1, 2, 3, 4, 5]
                    && summary.cusps.map(\.id) == [1, 3],
                    "Invalid coordinates must not produce positions or renumber cusps")
        try require(summary.elements == [1, 2, 1, 1] && summary.modalities == [3, 1, 1]
                    && summary.polarities == [2, 3] && summary.houseQualities == [3, 1, 1],
                    "Visible-object tally must follow zodiac and house classifications")
        let heights: [CGFloat] = [300, 600, 900, 1200]
        for height in heights {
            for detail in [false, true] {
                let header: CGFloat = 35
                let content = ChartInspectorSummaryData.contentHeight(availableHeight: height, measuredHeight: 1000,
                                                                        headerHeight: header, showingDetail: detail)
                try require(content >= 0 && content + header <= height * (detail ? 0.44 : 0.52),
                            "Upper summary cannot displace the lower pane")
                let short = ChartInspectorSummaryData.contentHeight(availableHeight: height, measuredHeight: 40,
                                                                      headerHeight: header, showingDetail: detail)
                try require(short == 40, "Collapsed groups must give unused space back to the lower pane")
            }
        }

        let model = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("summary.json"))
        model.preferences = ChartPreferences(enabledObjects: [1, 2], enabledAspects: Set(1...5))
        model.calculate()
        try await waitUntilFinished { model.isCalculating }
        guard let actual = model.chartInspectorSummary, let visible = model.displaySnapshot else {
            throw WorkspaceTestFailure(description: "Natal summary must be backed by engine output")
        }
        try require(actual.input == model.input && actual.place == model.place
                    && actual.julianDay == visible.julianDay
                    && actual.positions == visible.positions && actual.cusps.count == visible.houseCusps.count
                    && Set(actual.positions.map(\.id)) == [1, 2],
                    "Summary must use the current real filtered chart and matching metadata")
        try require(actual.elements.reduce(0, +) == 2 && actual.modalities.reduce(0, +) == 2
                    && actual.polarities.reduce(0, +) == 2,
                    "Hidden principal planets must not be counted in the summary")
        model.selectHouse(3)
        try require(model.selectedHouse == 3 && !model.showsAspectList && model.chartInspectorSummary != nil,
                    "Cusp row uses the same interpretation navigation as the wheel")
        model.returnToAspectList()
        model.selectPlanet(1)
        try require(model.selectedPosition?.id == 1 && !model.showsAspectList && model.chartInspectorSummary != nil,
                    "Object row opens the same interpretation without losing summary data")
        model.returnToAspectList()
        try require(model.showsAspectList, "Back must restore aspects beneath the data")
        let otherSections: [AppSection] = [.relationships, .transits, .graphics, .reports, .library, .planets, .aspects, .savedCharts]
        for section in otherSections {
            model.section = section
            try require(model.chartInspectorSummary == nil, "Do not attach an unrelated natal summary to other workspaces")
        }
        model.section = .chart
        model.input.year += 1
        try require(model.chartInspectorSummary == nil, "New input must not display an old summary and a new date")
        model.calculate()
        try await waitUntilFinished { model.isCalculating }
        try require(model.chartInspectorSummary?.input == model.input
                    && model.chartInspectorSummary?.julianDay != actual.julianDay,
                    "Recalculation publishes corresponding new metadata and coordinates")
        model.preferences = .defaults
        try await waitUntilFinished { model.isCalculating }
    }

    static func checkFixedStarResearch(engine: AstrologEngine, folder: URL) async throws {
        let previous = UserDefaults.standard.object(forKey: "chartPreferences")
        defer { UserDefaults.standard.set(previous, forKey: "chartPreferences") }
        let model = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("stars.json"))
        model.preferences = .defaults
        model.input = ChartInput(year: 2000, month: 1, day: 1, hour: 12, utcOffset: 3, longitude: 37.6173, latitude: 55.7558)
        model.calculate()
        try await waitUntilFinished { model.isCalculating }
        let original = model.snapshot?.positions
        try require(original != nil && original!.allSatisfy { !$0.isFixedStar }, "Legacy wheel remains star-off")
        model.section = .stars
        try await waitUntilFinished { model.starStudyIsRunning }
        try require(model.starStudyPositions.count == 50 && !model.starStudyConjunctions.isEmpty,
                    "Research has real star positions and closest conjunctions without enabling the wheel")
        try require(model.snapshot?.positions == original && model.chartInspectorSummary == nil,
                    "Research must not overwrite chart data or display unrelated chart summary")
        model.selectStudyStar(84)
        try require(model.selectedPosition?.id == 84 && model.inspectedAspect == nil && model.relevantPassages.isEmpty,
                    "Star selection must not invent library text")
        if let conjunction = model.starStudyConjunctions.first {
            model.selectStudyConjunction(conjunction)
            try require(model.inspectedAspect == conjunction && model.selectedPosition == nil,
                        "Conjunction selection opens corresponding inspector")
        }
        let oldJD = model.starStudy?.julianDay
        model.input.day = 2
        model.calculate()
        try require(model.starStudy == nil, "Old star data must not display with new date")
        try await waitUntilFinished { model.starStudyIsRunning || model.isCalculating }
        try require(model.starStudy?.julianDay != nil && model.starStudy?.julianDay != oldJD, "Changed chart recomputes star data")
        model.section = .chart
        try require(model.starStudy == nil, "Leaving research discards stale state")
        model.preferences = ChartPreferences(showsFixedStars: true, enabledStars: [84, 99])
        try await waitUntilFinished { model.isCalculating }
        try require(Set(model.displaySnapshot?.positions.filter(\.isFixedStar).map(\.id) ?? []) == [84, 99],
                    "Selected star layer reaches the actual native wheel")
        try require(model.chartInspectorSummary?.fixedStarCount == 2 &&
                    model.chartInspectorSummary?.positions.allSatisfy { !FixedStarCatalog.contains($0.id) } == true,
                    "Compact summary counts stars separately without changing planetary distribution")
        model.preferences = .defaults
        try await waitUntilFinished { model.isCalculating }
        try require(model.displaySnapshot?.positions.allSatisfy { !$0.isFixedStar } == true, "Disabling layer restores chart")
    }

    static func checkRobsonResearch(engine: AstrologEngine, folder: URL, root: URL) async throws {
        let previous = UserDefaults.standard.object(forKey: "chartPreferences")
        defer { UserDefaults.standard.set(previous, forKey: "chartPreferences") }
        let model = WorkspaceModel(engine: engine, databaseURL: folder.appendingPathComponent("robson.json"),
                                   robsonURL: root.appendingPathComponent("Resources/Robson1923.json"))
        model.library = nil // Explicitly test without the user's private collection.
        model.preferences = ChartPreferences(starOrb: 3)
        model.input = ChartInput(year: 2000, month: 1, day: 1, hour: 12, utcOffset: 3, longitude: 37.6173, latitude: 55.7558)
        model.calculate()
        try await waitUntilFinished { model.isCalculating }
        model.section = .stars
        try await waitUntilFinished { model.starStudyIsRunning }
        model.selectStudyStar(84)
        try require(model.hasRelevantLibrary && model.relevantPassages.count == 1 &&
                    model.relevantPassages[0].bindings == ["star:84"],
                    "Real star selection opens Robson without an imported personal file")
        model.selectStudyStar(133)
        try require(model.hasRelevantLibrary && model.relevantPassages.isEmpty,
                    "Unmatched object remains without interpretation")
        guard let exact = model.starStudyConjunctions.first(where: {
            !(model.robsonLibrary?.forAspect(first: $0.first, second: $0.second, angle: $0.angle).isEmpty ?? true)
        }) else { throw WorkspaceTestFailure(description: "Real chart must contain a supported direct conjunction") }
        model.selectStudyConjunction(exact)
        try require(model.hasRelevantLibrary && model.relevantPassages.count == 1 &&
                    model.relevantPassages[0].bindings.first?.hasPrefix("star-conjunction:") == true,
                    "Actual research conjunction opens exact source passage")
        model.library = model.robsonLibrary
        try require(model.relevantPassages.count == 1, "Selecting the Robson library does not duplicate its automatic supplementary lookup")
        model.section = .chart
        model.selectPlanet(1)
        try require(model.relevantPassages.isEmpty, "Robson is not substituted for ordinary planetary descriptions")
        model.preferences = .defaults
        try await waitUntilFinished { model.isCalculating }
    }

    static func main() async {
        do {
            let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? FileManager.default.currentDirectoryPath)
            let engine = AstrologEngine(executableURL: root.appendingPathComponent("Engine/bin/astrolog"),
                                       resourceURL: root.appendingPathComponent("Upstream/Astrolog"))
            let previousLanguage = UserDefaults.standard.object(forKey: "appLanguage")
            let previousPreferences = UserDefaults.standard.object(forKey: "chartPreferences")
            UserDefaults.standard.set("ru", forKey: "appLanguage")
            UserDefaults.standard.removeObject(forKey: "chartPreferences")
            defer {
                UserDefaults.standard.set(previousLanguage, forKey: "appLanguage")
                UserDefaults.standard.set(previousPreferences, forKey: "chartPreferences")
            }
            var checks: [String] = []
            let dbFolder = FileManager.default.temporaryDirectory.appendingPathComponent("AstraGlass-workspace-db-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: dbFolder) }
            try await checkMoscowFold(engine: engine, root: root, databaseURL: dbFolder.appendingPathComponent("moscow.json"))
            checks.append("Moscow 2014-10-26 01:30 +04:00 and +03:00 survive editor save, relaunch and both comparison modes")

            try await checkTimeNavigation(engine: engine, folder: dbFolder)
            checks.append("Calendar/DST and rapid primary/secondary time navigation")
            try checkCompactEditor(engine: engine, folder: dbFolder)
            try await checkPlaybackAndCalendar(engine: engine, folder: dbFolder)
            checks.append("Real-ephemeris playback through DST fold, atomic frame, cancellation, private UTC calendar format")
            try await checkTransitTimeline(engine: engine, folder: dbFolder)
            checks.append("Typed Astrolog transit events, nearest-minute jump, preferences and cancellation")

            try await checkAspectInspector(engine: engine, folder: dbFolder)
            checks.append("Aspect inspector: new and reopened charts, library lookup, back navigation, comparisons and filters")
            try await checkChartInspectorSummary(engine: engine, folder: dbFolder)
            checks.append("Compact chart inspector: real filtered data, tally, bounded panes, selection and stale-data rejection")

            try await checkFixedStarResearch(engine: engine, folder: dbFolder)
            checks.append("Fixed-star research, native wheel preferences, separate tally, and stale-data rejection")
            try await checkRobsonResearch(engine: engine, folder: dbFolder, root: root)
            checks.append("Robson supplement follows real research selections and independent private collection")

            let model = WorkspaceModel(engine: engine, databaseURL: dbFolder.appendingPathComponent("workspace.json"))
            model.errorMessage = nil // Bundled books are optional in this headless harness.

            let savedSecondary = SavedChart(title: "Вторая карта из файла", place: "Катманду",
                                            input: ChartInput(utcOffset: 5.75, longitude: 85.324, latitude: 27.7172))
            let restoredSecondary = try JSONDecoder().decode(SavedChart.self, from: JSONEncoder().encode(savedSecondary))
            let originalPrimary = model.input
            try model.applyChart(restoredSecondary, secondary: true)
            try require(model.secondaryPlace == savedSecondary.place && model.secondaryTitle == savedSecondary.title
                        && model.secondaryInput == savedSecondary.input && model.input == originalPrimary,
                        "Opening a second chart must retain its place and input without changing the first chart")
            try require(model.secondaryDateSummary.contains("UTC+05:45"),
                        "Second chart must show its own fractional UTC offset")
            model.secondaryInput.utcOffset = -3.5
            try require(model.secondaryDateSummary.contains("UTC−03:30"),
                        "Negative fractional UTC offsets must retain both sign and minutes")
            checks.append("Second-chart file import preserves place, title, coordinates and visible UTC offset")

            var invalid = savedSecondary
            invalid.input.day = 32
            do {
                try model.applyChart(invalid)
                throw WorkspaceTestFailure(description: "Invalid imported date was accepted")
            } catch is WorkspaceTestFailure { throw WorkspaceTestFailure(description: "Invalid imported date was accepted") }
            catch { }
            try require(model.input == originalPrimary && model.place == "Москва",
                        "Invalid imported charts must leave existing inputs unchanged")
            invalid = savedSecondary
            invalid.format = "AstraGlass.chart.v999"
            do {
                try model.applyChart(invalid, secondary: true)
                throw WorkspaceTestFailure(description: "Unknown file format was accepted")
            } catch is WorkspaceTestFailure { throw WorkspaceTestFailure(description: "Unknown file format was accepted") }
            catch { }
            try require(model.secondaryInput.utcOffset == -3.5,
                        "Unknown file formats must not overwrite the second chart")
            checks.append("Invalid dates and unsupported chart versions are rejected before modifying workspace data")

            model.secondaryInput.utcOffset = 5.75
            model.runMonthlyTransits()
            try await waitUntilFinished { model.reportIsRunning }
            try require(model.report.contains("Transits during Jan 2000 (ST Zone 5:45E)"),
                        "Monthly transit events must use the second chart's explicit UTC offset")
            try require(model.report.contains("12:00pm (ST Zone 3E)"),
                        "Setting the transit offset must not alter the natal time or offset")
            checks.append("Monthly transits use the secondary UTC offset and preserve natal chart time")

            model.calculate()
            try await waitUntilFinished { model.isCalculating }
            try require(model.snapshot != nil, "Initial chart must finish")
            model.runReport()
            try await waitUntilFinished { model.reportIsRunning }
            try require(!model.report.isEmpty, "Initial report must finish")
            model.renderGraphic()
            try await waitUntilFinished { model.graphicIsRunning }
            try require(model.graphicData != nil, "Initial graphic must finish")

            let renderedName = model.graphicExportName
            model.selectedGraphic = .composite
            try require(model.graphicExportName == renderedName && renderedName == GraphicPreset.natal.title,
                        "Changing the picker must not relabel the existing graphic export")
            checks.append("Graphic export name belongs to rendered preset, not current picker selection")

            model.input.year += 1
            try require(model.snapshot == nil && model.report.isEmpty && model.comparison == nil && model.graphicData == nil && model.graphicImage == nil,
                        "Changed primary input must clear every previous result")
            try require(model.graphicCaption.isEmpty && model.graphicExportName.isEmpty,
                        "Changed primary input must clear graphic provenance")
            checks.append("Primary input changes invalidate chart, report, graphic, and export metadata")

            model.calculate()
            model.runComparison(transit: false)
            model.renderGraphic()
            model.input.year += 1
            try await Task.sleep(for: .milliseconds(250))
            try require(model.snapshot == nil && model.report.isEmpty && model.comparison == nil && model.graphicData == nil,
                        "Canceled jobs must not republish old primary results")
            try require(!model.isCalculating && !model.reportIsRunning && !model.graphicIsRunning,
                        "Invalidated jobs must clear busy states")
            checks.append("Pending primary calculations cannot republish after input changes")

            model.calculate()
            try await waitUntilFinished { model.isCalculating }
            let primaryDay = model.snapshot?.julianDay
            model.runComparison(transit: false)
            model.renderGraphic()
            model.secondaryInput.year += 1
            try await Task.sleep(for: .milliseconds(250))
            try require(model.snapshot?.julianDay == primaryDay && primaryDay != nil,
                        "Secondary input must preserve the independent natal result")
            try require(model.report.isEmpty && model.comparison == nil && model.graphicData == nil && !model.reportIsRunning && !model.graphicIsRunning,
                        "Secondary input must invalidate pending derived outputs")
            checks.append("Secondary changes cancel dependent results while preserving the natal chart")

            for transit in [false, true] {
                model.runComparison(transit: transit)
                try await waitUntilFinished { model.reportIsRunning }
                try require(model.comparison?.transit == transit && !(model.comparison?.aspects.isEmpty ?? true), "Both native comparison modes must publish their real grid")
            }
            model.secondaryInput.day += 1
            try require(model.comparison == nil, "Changed comparison input must discard the completed wheel")
            model.runComparison(transit: false)
            model.cancelReport()
            try await Task.sleep(for: .milliseconds(150))
            try require(model.comparison == nil && !model.reportIsRunning, "Canceled comparison must not publish a late wheel")
            checks.append("Native comparison results switch modes, invalidate completed wheels and cancel pending calculations")

            model.runReport()
            try await waitUntilFinished { model.reportIsRunning }
            try require(!model.report.isEmpty, "Replacement test needs a prior report")
            model.runReport(options: ["-i", "not-allowed"], name: "Rejected replacement")
            try require(model.report.isEmpty, "Starting replacement must immediately clear the previous report")
            try await waitUntilFinished { model.reportIsRunning }
            try require(model.report.isEmpty && model.errorMessage != nil,
                        "Failed replacement cannot leave prior content under its new title")
            checks.append("Failed replacement reports never expose previous content under a new title")

            model.errorMessage = nil
            model.renderGraphic()
            model.title = "Updated primary title"
            try await Task.sleep(for: .milliseconds(250))
            try require(model.graphicData == nil && model.graphicCaption.isEmpty,
                        "An in-flight graphic cannot acquire a changed primary title")
            model.renderGraphic()
            try await waitUntilFinished { model.graphicIsRunning }
            try require(model.graphicCaption.contains(model.title) && model.graphicCaption.contains(model.secondaryTitle),
                        "Comparison graphic caption must use both captured chart titles")
            model.secondaryTitle = "Updated secondary title"
            try require(model.graphicData == nil && model.graphicCaption.isEmpty,
                        "Changing the secondary title must invalidate prior comparison output")
            checks.append("Graphic captions capture both titles and are invalidated when either changes")

            model.preferences = ChartPreferences(enabledObjects: [1, 2], enabledAspects: [])
            try require(model.snapshot == nil && model.report.isEmpty && model.comparison == nil && model.graphicData == nil,
                        "Preference changes must invalidate all prior results")
            try await waitUntilFinished { model.isCalculating }
            try require(Set(model.displaySnapshot?.positions.map(\.id) ?? []) == [1, 2]
                        && model.displaySnapshot?.aspects.isEmpty == true,
                        "Recalculation and export snapshot must honor selected objects and disabled aspects")
            let restoredPreferences = try JSONDecoder().decode(ChartPreferences.self,
                from: UserDefaults.standard.data(forKey: "chartPreferences")!)
            try require(restoredPreferences == model.preferences, "Preferences must survive relaunch")
            checks.append("Settings invalidate stale results, filter the actual engine snapshot and persist")

            let originalPack = model.interpretationPack
            let originalLibraryCount = model.library?.records.count
            model.errorMessage = nil
            if let unavailable = InterpretationPack.allCases.first(where: { $0.url == nil }) {
                try require(!InterpretationPack.available.contains(unavailable), "Missing collection must not be selectable")
                model.selectInterpretationPack(unavailable)
                try require(model.errorMessage == nil && model.interpretationPack == originalPack
                            && model.library?.records.count == originalLibraryCount,
                            "A stale selection must preserve the current collection without an alert")
            }
            checks.append("Unavailable interpretation collections are absent from the picker and stale selections are harmless")

            let dbURL = dbFolder.appendingPathComponent("charts.json")
            let dbModel = WorkspaceModel(engine: engine, databaseURL: dbURL)
            dbModel.creatingChart = true
            try dbModel.commitEditorChart(savedSecondary, secondary: false)
            try require(dbModel.savedCharts.count == 1 && dbModel.currentChartID != nil, "Apply automatically saves a new chart")
            let dbID = dbModel.currentChartID
            dbModel.creatingChart = false
            var edited = savedSecondary; edited.title = "Изменённая сохранённая карта"
            try dbModel.commitEditorChart(edited, secondary: false)
            try require(dbModel.savedCharts.count == 1 && dbModel.currentChartID == dbID, "Edit updates one database record")
            let reopenedModel = WorkspaceModel(engine: engine, databaseURL: dbURL)
            try require(reopenedModel.savedCharts.count == 1, "Database list survives a new workspace")
            reopenedModel.openStoredChart(reopenedModel.savedCharts[0])
            try await waitUntilFinished { reopenedModel.isCalculating }
            try require(reopenedModel.title == edited.title && reopenedModel.input == edited.input && reopenedModel.snapshot != nil, "Reopen restores and calculates persisted input")
            reopenedModel.openStoredChart(reopenedModel.savedCharts[0], secondary: true)
            try require(reopenedModel.secondaryInput == edited.input, "Saved chart can be opened as the second chart")
            checks.append("JSON database autosave, update without duplicates, relaunch, recalculation and second-chart reopen")

            let exportedDB = dbFolder.appendingPathComponent("export.json")
            try dbModel.exportChartDatabase(to: exportedDB)
            let importedModel = WorkspaceModel(engine: engine, databaseURL: dbFolder.appendingPathComponent("import/charts.json"))
            try importedModel.importChartDatabase(from: exportedDB)
            try require(importedModel.savedCharts == dbModel.savedCharts && importedModel.section == .savedCharts,
                        "Database import refreshes saved list with stable record identities")
            importedModel.openStoredChart(importedModel.savedCharts[0])
            try await waitUntilFinished { importedModel.isCalculating }
            try require(importedModel.snapshot != nil && importedModel.input == edited.input, "Imported chart reopens and calculates")
            try importedModel.importChartDatabase(from: exportedDB)
            try require(importedModel.savedCharts.count == 1 && importedModel.databaseNotice != nil, "Repeat import reports outcome without duplicates")
            checks.append("Whole database import/export, refreshed list, imported chart calculation and duplicate-free reimport")

            // Loading B in the editor while A is open must update B, not A.
            let originalRecord = dbModel.savedCharts[0]
            dbModel.creatingChart = true
            var anotherChart = savedSecondary; anotherChart.title = "Карта Б"
            anotherChart.input.hour = 23; anotherChart.input.minute = 47
            try dbModel.commitEditorChart(anotherChart, secondary: false)
            let anotherID = dbModel.currentChartID!
            dbModel.openStoredChart(originalRecord)
            dbModel.creatingChart = false
            var loadedEdit = anotherChart; loadedEdit.title = "Карта Б после редактора"
            try dbModel.commitEditorChart(loadedEdit, secondary: false, loadedChartID: anotherID)
            try require(dbModel.savedCharts.count == 2 && dbModel.currentChartID == anotherID
                        && dbModel.input == loadedEdit.input && dbModel.title == loadedEdit.title,
                        "Apply must open and update the explicitly loaded record without duplicates")
            try require(dbModel.savedCharts.first(where: { $0.id == originalRecord.id }) == originalRecord,
                        "Loading B must never overwrite previously open A")
            let primaryBeforeSecondaryLoad = dbModel.input
            dbModel.creatingChart = true
            try dbModel.commitEditorChart(originalRecord.chart, secondary: true, loadedChartID: originalRecord.id)
            try require(dbModel.input == primaryBeforeSecondaryLoad && dbModel.secondaryInput == originalRecord.chart.input
                        && dbModel.savedCharts.count == 2, "Loaded saved record also works in the second-chart editor")
            let exactConjunction = ChartAspect(first: 1, second: 3, kind: 1, angle: 0, orb: 0)
            dbModel.selectAspect(exactConjunction)
            try require(dbModel.selectedAspect == exactConjunction && dbModel.showInspector,
                        "Conjunction selection must open its aspect inspector")
            checks.append("Editor library load preserves record identity, avoids overwriting another chart, supports second chart; conjunction inspector selection")

            try await waitUntilFinished { reopenedModel.isCalculating }
            let corpusURL = root.appendingPathComponent("Resources/interpretations.json")
            if FileManager.default.fileExists(atPath: corpusURL.path) {
                reopenedModel.library = try InterpretationLibrary(url: corpusURL)
            }
            for house in 1...12 {
                reopenedModel.selectSign(3)
                reopenedModel.selectAspect(exactConjunction)
                reopenedModel.showInspector = false
                reopenedModel.selectHouse(house)
                try require(reopenedModel.selectedHouse == house && reopenedModel.selectedSign == nil
                            && reopenedModel.selectedAspect == nil && reopenedModel.showInspector,
                            "Selecting any house must open its inspector and clear competing selections")
                if let library = reopenedModel.library, let cusps = reopenedModel.snapshot?.houseCusps {
                    let expected = library.forHouse(number: house, sign: AstroStyle.sign(cusps[house - 1]))
                    try require(!expected.isEmpty && reopenedModel.relevantPassages.map(\.id) == expected.map(\.id),
                                "House inspector must display the selected house and actual cusp-sign passages")
                }
                reopenedModel.selectPlanet(1)
                try require(reopenedModel.selectedHouse == nil, "Planet selection must leave the house inspector")
            }
            checks.append("All twelve houses open the inspector with matching passages; planet selection clears house selection")

            let result: [String: Any] = ["passed": checks.count, "failed": 0, "checks": checks,
                                         "timestamp": ISO8601DateFormatter().string(from: Date())]
            let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        } catch {
            FileHandle.standardError.write(Data("FAIL: \(error)\n".utf8))
            exit(1)
        }
    }
}
