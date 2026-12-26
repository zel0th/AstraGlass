import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
final class WorkspaceModel: ObservableObject {
    @Published var title = L10n.text("Пример · 1 января 2000") {
        didSet { if title != oldValue { pauseTimeAnimation(); invalidateDerivedResults() } }
    }
    @Published var place = L10n.text("Москва") {
        didSet { if place != oldValue { pauseTimeAnimation(); invalidateDerivedResults() } }
    }
    @Published var input = ChartInput() {
        didSet { if input != oldValue && !committingAnimationFrame { pauseTimeAnimation(); invalidateChart(); invalidateDerivedResults() } }
    }
    @Published var secondaryInput = ChartInput(year: 2000, month: 6, day: 1) {
        didSet {
            if secondaryInput != oldValue && !committingAnimationFrame {
                pauseTimeAnimation()
                let preserve = Self.sameTransitMonth(secondaryInput, oldValue)
                invalidateDerivedResults(preserveTimeline: preserve)
            }
        }
    }
    @Published var secondaryTitle = L10n.text("Вторая карта") {
        didSet { if secondaryTitle != oldValue { pauseTimeAnimation(); invalidateDerivedResults() } }
    }
    @Published var secondaryPlace = L10n.text("Москва") {
        didSet { if secondaryPlace != oldValue { pauseTimeAnimation(); invalidateDerivedResults() } }
    }
    @Published var snapshot: ChartSnapshot?
    @Published private(set) var starStudy: ChartSnapshot?
    @Published private(set) var starStudyIsRunning = false
    @Published private(set) var starStudyError: String?
    @Published private(set) var selectedStudyStar: Int?
    @Published private(set) var selectedStudyConjunction: ChartAspect?
    private var starStudyTask: Task<Void, Never>?
    @Published var selectedPlanet: Int?
    @Published var selectedAspect: ChartAspect?
    @Published var selectedSign: Int?
    @Published var selectedHouse: Int?
    @Published var selectedRecord: InterpretationRecord?
    @Published var section: AppSection? = .chart {
        didSet {
            guard section != oldValue else { return }
            pauseTimeAnimation()
            if oldValue == .transits && section != .transits { cancelTimelineWork(clearEvents: false) }
            if section == .stars {
                selectedSign = nil; selectedHouse = nil; selectedPlanet = nil; selectedAspect = nil
                calculateStarStudy()
            } else if oldValue == .stars {
                invalidateStarStudy()
            }
            if isComparisonSection || oldValue == .relationships || oldValue == .transits {
                selectedSign = nil
                selectedHouse = nil
            }
        }
    }
    @Published var library: InterpretationLibrary?
    @Published private(set) var robsonLibrary: InterpretationLibrary?
    @Published private(set) var interpretationPack: InterpretationPack = .podvodny
    @Published private(set) var savedCharts: [StoredChart] = []
    private(set) var currentChartID: UUID?
    private var secondaryChartID: UUID?
    private let chartDatabase: ChartDatabase
    @Published var isCalculating = false
    @Published var errorMessage: String? {
        didSet { if errorMessage != nil { pauseTimeAnimation() } }
    }
    @Published var databaseNotice: String?
    @Published var comparison: ComparisonSnapshot?
    @Published var comparisonPlanet: Int?
    @Published var comparisonSecondarySelected = false
    @Published var comparisonAspect: ChartAspect?
    @Published var report = ""
    @Published var reportTitle = L10n.text("Положения планет")
    @Published var reportIsRunning = false
    @Published var showEditor = false {
        didSet { if showEditor { pauseTimeAnimation() } }
    }
    @Published var editingSecondary = false
    @Published var creatingChart = false
    @Published var showInspector = true
    @Published var lastCalculation: Double = 0
    @Published var selectedReport = ReportPreset.positions
    @Published var expertOptions = "-v -g -a"
    @Published var librarySearch = ""
    @Published var libraryCategory = "Все"
    @Published var selectedGraphic = GraphicPreset.natal
    @Published var graphicImage: NSImage?
    @Published var graphicData: Data?
    @Published var graphicIsRunning = false
    @Published var graphicCaption = ""
    private(set) var graphicExportName = ""
    @Published var preferences: ChartPreferences = WorkspaceModel.loadPreferences() {
        didSet {
            guard preferences != oldValue else { return }
            pauseTimeAnimation()
            if let data = try? JSONEncoder().encode(preferences) { UserDefaults.standard.set(data, forKey: "chartPreferences") }
            invalidateDerivedResults()
            calculate()
        }
    }
    private static func loadPreferences() -> ChartPreferences {
        guard let data = UserDefaults.standard.data(forKey: "chartPreferences"),
              let value = try? JSONDecoder().decode(ChartPreferences.self, from: data) else { return .defaults }
        return value.normalized
    }
    @Published var timeStep = ChartTimeStep(rawValue: UserDefaults.standard.string(forKey: "chartTimeStep") ?? "") ?? .day {
        didSet {
            if timeStep != oldValue { pauseTimeAnimation() }
            UserDefaults.standard.set(timeStep.rawValue, forKey: "chartTimeStep")
        }
    }
    @Published var animationSpeed = ChartAnimationSpeed(rawValue: UserDefaults.standard.integer(forKey: "chartAnimationSpeed")) ?? .normal {
        didSet { UserDefaults.standard.set(animationSpeed.rawValue, forKey: "chartAnimationSpeed") }
    }
    @Published private(set) var animationDirection = 0
    var isAnimatingTime: Bool { animationDirection != 0 }
    private var animationTask: Task<Void, Never>?
    private var committingAnimationFrame = false
    private let unsavedCalendarNamespace = UUID()

    @Published private(set) var transitEvents: [TransitEvent]?
    @Published private(set) var timelineIsRunning = false
    @Published private(set) var jumpIsRunning = false
    private var timelineTask: Task<Void, Never>?
    private var jumpTask: Task<Void, Never>?

    let engine: AstrologEngine
    private var calculationTask: Task<Void, Never>?
    private var reportTask: Task<Void, Never>?
    private var graphicTask: Task<Void, Never>?

    init(engine: AstrologEngine = AstrologEngine(), databaseURL: URL = ChartDatabase.defaultURL,
         robsonURL: URL? = InterpretationPack.robson.url) {
        self.engine = engine
        self.chartDatabase = ChartDatabase(url: databaseURL)
        if let robsonURL { robsonLibrary = try? InterpretationLibrary(url: robsonURL) }
        let preferred = UserDefaults.standard.string(forKey: "interpretationPack").flatMap { InterpretationPack(rawValue: $0) }
        let bundledURL = InterpretationPack.podvodny.url
        if let bundledURL {
            do {
                try InterpretationLibrary.preserveEmbeddedIndex(bundledURL)
            } catch {
                // A failed copy must not prevent use of the embedded library.
                errorMessage = L10n.text("Не удалось сохранить встроенные тексты для будущих обновлений: ", "Unable to preserve embedded texts for future updates: ") + error.localizedDescription
            }
        }
        let available = InterpretationPack.available
        let preferenceOrder: [InterpretationPack?] = [preferred, .custom, .podvodny, .robson]
        let candidates = preferenceOrder.compactMap { $0 }
        var attempted = Set<InterpretationPack>()
        for pack in candidates where available.contains(pack) && attempted.insert(pack).inserted {
            do {
                library = try InterpretationLibrary.load(pack)
                interpretationPack = pack
                break
            } catch {
                errorMessage = L10n.text("Не удалось открыть тексты: ", "Unable to open texts: ") + error.localizedDescription
            }
        }
        reloadCharts()
        AppProfiler.startIfRequested()
    }

    var displaySnapshot: ChartSnapshot? {
        guard let snapshot else { return nil }
        return preferences.applying(to: snapshot)
    }
    var isNativeChartSection: Bool { (section ?? .chart) == .chart }

    /// The graphic/export and comparison workspaces are independent. Never
    /// show a natal data block there or while a new primary calculation loads.
    var chartInspectorSummary: ChartInspectorSummaryData? {
        guard isNativeChartSection, let displaySnapshot else { return nil }
        return ChartInspectorSummaryData(input: input, place: place, snapshot: displaySnapshot)
    }

    var unavailableObjectNames: [String] { displaySnapshot?.unavailableObjects.map { AstroStyle.name($0) } ?? [] }
    var selectedPosition: PlanetPosition? {
        if section == .stars { return starStudy?.positions.first { $0.id == selectedStudyStar } }
        return snapshot?.positions.first { $0.id == selectedPlanet }
    }
    var starStudyPositions: [PlanetPosition] { starStudy?.positions.filter(\.isFixedStar) ?? [] }
    var starStudyConjunctions: [ChartAspect] {
        starStudy?.aspects.filter { FixedStarCatalog.contains($0.first) != FixedStarCatalog.contains($0.second) }
            .sorted { $0.orb == $1.orb ? $0.id < $1.id : $0.orb < $1.orb } ?? []
    }
    func selectStudyStar(_ id: Int) {
        guard section == .stars, starStudyPositions.contains(where: { $0.id == id }) else { return }
        selectedStudyStar = id; selectedStudyConjunction = nil; showInspector = true
    }
    func selectStudyConjunction(_ aspect: ChartAspect) {
        guard section == .stars, starStudyConjunctions.contains(aspect) else { return }
        selectedStudyConjunction = aspect; selectedStudyStar = nil; showInspector = true
    }
    private func invalidateStarStudy() {
        starStudyTask?.cancel(); starStudyTask = nil
        starStudy = nil; starStudyError = nil; starStudyIsRunning = false
        selectedStudyStar = nil; selectedStudyConjunction = nil
    }
    func calculateStarStudy() {
        invalidateStarStudy()
        guard section == .stars else { return }
        let chart = input, options = preferences
        starStudyIsRunning = true
        starStudyTask = Task {
            do {
                let result = try await engine.calculateStars(chart, preferences: options)
                guard !Task.isCancelled, section == .stars, input == chart, preferences == options else { return }
                starStudy = result; starStudyIsRunning = false
            } catch is CancellationError { }
            catch {
                if !Task.isCancelled, section == .stars, input == chart, preferences == options {
                    starStudyError = error.localizedDescription; starStudyIsRunning = false
                }
            }
        }
    }
    var mainPlanets: [PlanetPosition] { snapshot?.positions.filter { (1...10).contains($0.id) } ?? [] }
    var isComparisonSection: Bool { section == .relationships || section == .transits }

    var hasAspectBrowser: Bool {
        switch section ?? .chart {
        case .chart, .planets, .aspects, .relationships, .transits: true
        default: false
        }
    }

    var showsAspectList: Bool {
        guard hasAspectBrowser else { return false }
        if isComparisonSection && !comparisonIsVisible { return true }
        guard selectedHouse == nil && selectedSign == nil else { return false }
        return isComparisonSection
            ? comparisonAspect == nil && comparisonPlanet == nil
            : selectedAspect == nil && selectedPlanet == nil
    }

    /// Use exactly the active wheel's grid, including minor aspects and
    /// directed pairs. A pending comparison must never show natal rows.
    var inspectorAspects: [ChartAspect] {
        let aspects: [ChartAspect]
        if isComparisonSection {
            guard comparisonIsVisible, let comparison else { return [] }
            aspects = comparison.aspects
        } else {
            aspects = displaySnapshot?.visibleAspects ?? []
        }
        return aspects.sorted { abs($0.orb) < abs($1.orb) }
    }

    var inspectedAspect: ChartAspect? {
        if section == .stars { return selectedStudyConjunction }
        return isComparisonSection ? (comparisonIsVisible ? comparisonAspect : nil) : selectedAspect
    }

    func openInspectorAspect(_ aspect: ChartAspect) {
        if isComparisonSection {
            guard comparisonIsVisible else { return }
            selectComparisonAspect(aspect)
        } else {
            selectAspect(aspect)
        }
    }

    func returnToAspectList() {
        selectedSign = nil
        selectedHouse = nil
        if isComparisonSection {
            comparisonPlanet = nil
            comparisonAspect = nil
            comparisonSecondarySelected = false
        } else {
            selectedPlanet = nil
            selectedAspect = nil
        }
        showInspector = true
    }

    var comparisonIsVisible: Bool {
        (section == .relationships && comparison?.transit == false) || (section == .transits && comparison?.transit == true)
    }
    var comparisonPosition: PlanetPosition? {
        guard comparisonIsVisible, let id = comparisonPlanet else { return nil }
        return (comparisonSecondarySelected ? comparison?.secondary : comparison?.primary)?.positions.first { $0.id == id }
    }
    func selectComparisonPlanet(_ id: Int, secondary: Bool) {
        comparisonPlanet = id; comparisonSecondarySelected = secondary; comparisonAspect = nil
        selectedSign = nil; selectedHouse = nil; showInspector = true
    }
    func selectComparisonAspect(_ aspect: ChartAspect) {
        comparisonAspect = aspect; comparisonPlanet = nil; selectedSign = nil; selectedHouse = nil; showInspector = true
    }
    func selectComparisonHouse(_ house: Int) {
        selectedHouse = house; selectedSign = nil; comparisonPlanet = nil; comparisonAspect = nil; showInspector = true
    }
    func selectComparisonSign(_ sign: Int) {
        selectedSign = sign; selectedHouse = nil; comparisonPlanet = nil; comparisonAspect = nil; showInspector = true
    }
    var inspectorCusps: [Double]? { comparisonIsVisible ? comparison?.primary.houseCusps : snapshot?.houseCusps }
    private func positionPassages(_ position: PlanetPosition) -> [InterpretationRecord] {
        InterpretationLibrary.chartPosition(position, selected: library, fixedStars: robsonLibrary)
    }
    private func aspectPassages(_ aspect: ChartAspect) -> [InterpretationRecord] {
        InterpretationLibrary.chartAspect(aspect, selected: library, fixedStars: robsonLibrary)
    }
    var hasRelevantLibrary: Bool {
        if library != nil { return true }
        if selectedPosition?.isFixedStar == true || comparisonPosition?.isFixedStar == true { return robsonLibrary != nil }
        if let aspect = inspectedAspect, FixedStarCatalog.contains(aspect.first) || FixedStarCatalog.contains(aspect.second) {
            return robsonLibrary != nil
        }
        return false
    }
    var relevantPassages: [InterpretationRecord] {
        if let selectedRecord, section == .library { return [selectedRecord] }
        if section == .stars {
            if let aspect = selectedStudyConjunction { return aspectPassages(aspect) }
            if let star = selectedPosition { return positionPassages(star) }
            return []
        }
        if let selectedSign { return library?.forSign(index: selectedSign) ?? [] }
        if let house = selectedHouse, let cusps = inspectorCusps, cusps.indices.contains(house - 1) {
            return library?.forHouse(number: house, sign: AstroStyle.sign(cusps[house - 1])) ?? []
        }
        if comparisonIsVisible {
            if let aspect = comparisonAspect { return aspectPassages(aspect) }
            if let planet = comparisonPosition { return positionPassages(planet) }
            return []
        }
        if let selectedAspect { return aspectPassages(selectedAspect) }
        guard let p = selectedPosition else { return [] }
        return positionPassages(p)
    }
    var dateSummary: String { Self.dateSummary(for: input) }
    var secondaryDateSummary: String { Self.dateSummary(for: secondaryInput) }
    static func dateSummary(for input: ChartInput) -> String {
        let offsetMinutes = Int((abs(input.utcOffset) * 60).rounded())
        let zone = String(format: "UTC%@%02d:%02d", input.utcOffset < 0 ? "−" : "+", offsetMinutes / 60, offsetMinutes % 60)
        return String(format: "%02d.%02d.%04d · %02d:%02d · %@", input.day, input.month, input.year, input.hour, input.minute, zone)
    }
    var calculationSummary: String {
        (input.sidereal ? L10n.text("Сидерический зодиак", "Sidereal zodiac") : L10n.text("Тропический зодиак", "Tropical zodiac")) + " · " + houseSystemName(input.houseSystem)
    }
    var libraryResults: [InterpretationRecord] {
        library?.search(librarySearch, category: libraryCategory == "Все" ? nil : libraryCategory, limit: 200) ?? []
    }

    func calculate(debounce: Bool = false) {
        pauseTimeAnimation()
        invalidateChart()
        let chart = input
        isCalculating = true
        calculationTask = Task {
            let start = Date()
            do {
                if debounce { try await Task.sleep(for: .milliseconds(100)) }
                let result = try await engine.calculate(chart, preferences: preferences)
                guard !Task.isCancelled else { return }
                snapshot = result
                lastCalculation = Date().timeIntervalSince(start)
                selectedAspect = nil
                isCalculating = false
            } catch is CancellationError { }
            catch { if !Task.isCancelled { isCalculating = false; errorMessage = error.localizedDescription } }
        }
        if section == .stars { calculateStarStudy() }
    }

    // Any changed input invalidates both completed and in-flight dependent work.
    // Canceled tasks also check their cancellation state before publishing results.
    private func invalidateChart() {
        invalidateStarStudy()
        calculationTask?.cancel()
        calculationTask = nil
        snapshot = nil
        isCalculating = false
        lastCalculation = 0
        selectedPlanet = nil
        selectedAspect = nil
        selectedHouse = nil
        selectedSign = nil
    }

    private func invalidateReport() {
        reportTask?.cancel()
        reportTask = nil
        reportIsRunning = false
        report = ""
        comparison = nil
        comparisonPlanet = nil
        comparisonAspect = nil
        selectedSign = nil; selectedHouse = nil
    }

    private func invalidateGraphic() {
        graphicTask?.cancel()
        graphicTask = nil
        graphicIsRunning = false
        graphicData = nil
        graphicImage = nil
        graphicCaption = ""
        graphicExportName = ""
    }

    private func invalidateDerivedResults(preserveTimeline: Bool = false) {
        invalidateReport()
        invalidateGraphic()
        if preserveTimeline {
            jumpTask?.cancel(); jumpTask = nil; jumpIsRunning = false
        } else { cancelTimelineWork(clearEvents: true) }
    }

    private static func sameTransitMonth(_ first: ChartInput, _ second: ChartInput) -> Bool {
        var a = first, b = second
        a.day = 1; a.hour = 0; a.minute = 0
        b.day = 1; b.hour = 0; b.minute = 0
        if a.usesAutomaticTimeZone == true && b.usesAutomaticTimeZone == true {
            a.utcOffset = 0; b.utcOffset = 0
        }
        return a == b
    }

    var canNavigateTime: Bool {
        guard !showEditor, errorMessage == nil else { return false }
        switch section ?? .chart {
        case .chart, .planets, .stars, .aspects, .relationships, .transits: return true
        default: return false
        }
    }

    func changeTime(direction: Int) {
        pauseTimeAnimation()
        guard canNavigateTime else { return }
        do {
            if isComparisonSection {
                secondaryInput = try ChartTimeNavigation.advance(secondaryInput, step: timeStep, direction: direction)
                // A navigated comparison is a working chart, not an edit of
                // the saved second chart. Natal input is untouched.
                secondaryChartID = nil
                runComparison(transit: section == .transits, debounce: true)
            } else {
                input = try ChartTimeNavigation.advance(input, step: timeStep, direction: direction)
                calculate(debounce: true)
            }
        } catch { timeNavigationError(error) }
    }

    func chooseTransitDay(_ day: Int) {
        pauseTimeAnimation()
        guard section == .transits, canNavigateTime, day != secondaryInput.day else { return }
        do {
            secondaryInput = try ChartTimeNavigation.chooseDay(day, in: secondaryInput)
            secondaryChartID = nil
            runComparison(transit: true, debounce: true)
        } catch { timeNavigationError(error) }
    }

    /// The next frame is calculated before replacing the current frame. No
    /// timer-driven overlapping engine requests and no stale chart/date pairing.
    var canAnimateTime: Bool {
        section != .stars && canNavigateTime && !isCalculating && !reportIsRunning && !timelineIsRunning && !jumpIsRunning
    }

    func pauseTimeAnimation() {
        animationTask?.cancel()
        animationTask = nil
        if animationDirection != 0 { animationDirection = 0 }
    }

    func startTimeAnimation(direction: Int) {
        guard direction == 1 || direction == -1, canAnimateTime else { return }
        pauseTimeAnimation()
        let scope = section
        let comparing = isComparisonSection
        animationDirection = direction
        animationTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                do {
                    try await Task.sleep(for: self.animationSpeed.interval)
                    try Task.checkCancellation()
                    guard self.section == scope, self.canNavigateTime else {
                        self.pauseTimeAnimation(); return
                    }
                    let primary = self.input
                    let other = self.secondaryInput
                    let options = self.preferences
                    let started = Date()
                    let next = try ChartTimeNavigation.advance(comparing ? other : primary, step: self.timeStep, direction: direction)
                    if comparing {
                        let result = try await self.engine.comparison(primary, secondary: next, transit: scope == .transits, preferences: options)
                        try Task.checkCancellation()
                        guard self.section == scope, self.input == primary, self.secondaryInput == other, self.preferences == options else {
                            self.pauseTimeAnimation(); return
                        }
                        self.committingAnimationFrame = true
                        self.secondaryInput = next
                        self.committingAnimationFrame = false
                        self.secondaryChartID = nil
                        self.comparisonAspect = nil
                        self.report = ""
                        self.invalidateGraphic()
                        self.selectedHouse = nil; self.selectedSign = nil
                        if !Self.sameTransitMonth(next, other) { self.cancelTimelineWork(clearEvents: true) }
                        self.comparison = result
                    } else {
                        let result = try await self.engine.calculate(next, preferences: options)
                        try Task.checkCancellation()
                        guard self.section == scope, self.input == primary, self.preferences == options else {
                            self.pauseTimeAnimation(); return
                        }
                        self.committingAnimationFrame = true
                        self.input = next
                        self.committingAnimationFrame = false
                        // Animation is exploratory. Never silently replace a saved birth date.
                        self.currentChartID = nil
                        self.invalidateDerivedResults()
                        self.selectedAspect = nil
                        self.selectedHouse = nil; self.selectedSign = nil
                        self.snapshot = result
                        if let selected = self.selectedPlanet, !result.positions.contains(where: { $0.id == selected }) {
                            self.selectedPlanet = nil
                        }
                        self.lastCalculation = Date().timeIntervalSince(started)
                    }
                } catch is CancellationError { return }
                catch {
                    guard !Task.isCancelled else { return }
                    self.pauseTimeAnimation()
                    self.timeNavigationError(error)
                    return
                }
            }
        }
    }

    private func timeNavigationError(_ error: Error) {
        guard let civil = error as? CivilTimeError else { errorMessage = error.localizedDescription; return }
        switch civil {
        case .nonexistentTime:
            errorMessage = L10n.text("Такого местного времени не было из-за перевода часов. Измените шаг или дату.", "This local time did not exist because the clock moved. Change the step or date.")
        case .unsupportedCalendar:
            errorMessage = L10n.text("Автоматический часовой пояс и список событий доступны для дат с 1583 года.", "Automatic time zones and event lists are supported from 1583.")
        case .unknownTimeZone:
            errorMessage = L10n.text("Часовой пояс не найден. Проверьте данные карты.", "The time zone was not found. Check the chart details.")
        case .invalidDate:
            errorMessage = L10n.text("Недопустимая дата. Проверьте данные карты.", "Invalid date. Check the chart details.")
        }
    }

    func cancelTimelineWork(clearEvents: Bool = false) {
        timelineTask?.cancel(); timelineTask = nil; timelineIsRunning = false
        jumpTask?.cancel(); jumpTask = nil; jumpIsRunning = false
        if clearEvents { transitEvents = nil }
    }

    func loadTransitTimeline() {
        pauseTimeAnimation()
        guard section == .transits, !timelineIsRunning else { return }
        cancelTimelineWork(clearEvents: true)
        let primary = input, other = secondaryInput, options = preferences
        timelineIsRunning = true
        timelineTask = Task {
            do {
                let events = try await engine.transitEvents(primary, secondary: other, preferences: options)
                guard !Task.isCancelled, section == .transits else { return }
                transitEvents = events; timelineIsRunning = false
            } catch is CancellationError { }
            catch {
                guard !Task.isCancelled else { return }
                timelineIsRunning = false; timeNavigationError(error)
            }
        }
    }

    func jumpToTransit(_ event: TransitEvent) {
        pauseTimeAnimation()
        guard section == .transits, transitEvents?.contains(event) == true else { return }
        jumpTask?.cancel()
        let primary = input, other = secondaryInput, options = preferences
        jumpIsRunning = true
        jumpTask = Task {
            do {
                let moment = try await engine.refineTransit(event, primary: primary, secondary: other, preferences: options)
                guard !Task.isCancelled, section == .transits, secondaryInput == other, input == primary else { return }
                jumpTask = nil; jumpIsRunning = false
                secondaryInput = moment
                secondaryChartID = nil
                runComparison(transit: true, selectEvent: event)
            } catch is CancellationError { }
            catch {
                guard !Task.isCancelled else { return }
                jumpIsRunning = false; timeNavigationError(error)
            }
        }
    }

    func selectSign(_ index: Int) { selectedPlanet = nil; selectedSign = index; selectedAspect = nil; selectedHouse = nil; selectedRecord = nil; showInspector = true }
    func selectPlanet(_ id: Int) { selectedSign = nil; showInspector = true; selectedPlanet = id; selectedAspect = nil; selectedHouse = nil; selectedRecord = nil }
    func selectAspect(_ value: ChartAspect) { selectedPlanet = nil; selectedSign = nil; selectedAspect = value; selectedHouse = nil; selectedRecord = nil; showInspector = true }
    func selectHouse(_ number: Int) { selectedPlanet = nil; selectedSign = nil; selectedHouse = number; selectedAspect = nil; selectedRecord = nil; showInspector = true }

    func edit(secondary: Bool = false) { creatingChart = false; editingSecondary = secondary; showEditor = true }

    func newChart() {
        creatingChart = true
        editingSecondary = false
        showEditor = true
    }

    func reloadCharts() {
        do { savedCharts = try chartDatabase.load() }
        catch { errorMessage = L10n.text("Не удалось прочитать базу карт: ", "Unable to read chart database: ") + error.localizedDescription }
    }

    func save() {
        pauseTimeAnimation()
        do {
            let item = try chartDatabase.save(SavedChart(title: title, place: place, input: input), id: currentChartID)
            currentChartID = item.id
            reloadCharts()
            section = .savedCharts
        } catch { errorMessage = error.localizedDescription }
    }

    func commitEditorChart(_ chart: SavedChart, secondary: Bool, loadedChartID: UUID? = nil) throws {
        // Loading in the editor is a draft operation. Apply updates that record,
        // never the unrelated chart that happened to be open before the editor.
        let id = loadedChartID ?? (secondary ? secondaryChartID : (creatingChart ? nil : currentChartID))
        let item = try chartDatabase.save(chart, id: id)
        try applyChart(chart, secondary: secondary)
        if secondary { secondaryChartID = item.id } else { currentChartID = item.id; section = .chart }
        reloadCharts()
    }

    func openStoredChart(_ item: StoredChart, secondary: Bool = false) {
        pauseTimeAnimation()
        do {
            try applyChart(item.chart, secondary: secondary)
            if secondary { secondaryChartID = item.id; section = .relationships }
            else { currentChartID = item.id; section = .chart }
        } catch { errorMessage = error.localizedDescription }
    }

    func setChartMetadata(_ item: StoredChart, category: ChartCategory?, favorite: Bool) {
        do {
            try chartDatabase.updateMetadata(id: item.id, category: category, favorite: favorite)
            reloadCharts()
        } catch { errorMessage = error.localizedDescription }
    }

    func compareStoredCharts(primary: StoredChart, secondary: StoredChart) {
        pauseTimeAnimation()
        guard primary.id != secondary.id else { return }
        do {
            try applyChart(primary.chart)
            try applyChart(secondary.chart, secondary: true)
            currentChartID = primary.id; secondaryChartID = secondary.id
            section = .relationships
            runComparison(transit: false)
        } catch { errorMessage = error.localizedDescription }
    }

    func removeStoredChart(_ item: StoredChart) {
        do {
            try chartDatabase.remove(id: item.id)
            if currentChartID == item.id { currentChartID = nil }
            if secondaryChartID == item.id { secondaryChartID = nil }
            reloadCharts()
        } catch { errorMessage = error.localizedDescription }
    }

    func revealChartDatabase() { NSWorkspace.shared.activateFileViewerSelecting([chartDatabase.url]) }

    func restoreChartDatabase() {
        pauseTimeAnimation()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.text("Восстановить предыдущую базу карт?", "Restore the previous chart database?")
        alert.informativeText = L10n.text("Текущая база будет сохранена отдельным файлом, даже если повреждена. Затем будет открыта последняя резервная копия.", "The current database will be preserved as a separate file, even if it is corrupt. Then the last backup will be opened.")
        alert.addButton(withTitle: L10n.text("Отмена", "Cancel"))
        alert.addButton(withTitle: L10n.text("Восстановить", "Restore"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        do {
            try chartDatabase.restoreBackup()
            currentChartID = nil; secondaryChartID = nil
            reloadCharts()
            databaseNotice = L10n.text("Резервная копия восстановлена. Откройте сохранённую карту заново.", "Backup restored. Reopen a saved chart.")
            section = .savedCharts
        } catch { errorMessage = error.localizedDescription }
    }

    func openReleases() {
        pauseTimeAnimation()
        if let url = URL(string: "https://github.com/zel0th/AstraGlass/releases") {
            NSWorkspace.shared.open(url)
        }
    }


    func importChartDatabase() {
        pauseTimeAnimation()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false
        panel.title = L10n.text("Импортировать базу карт", "Import chart database")
        panel.message = L10n.text("Карты будут объединены с текущей базой. Для совпадающих карт сохраняется более свежая запись.", "Charts will be merged with the current database. The newer revision of each matching chart is kept.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try importChartDatabase(from: url) }
        catch { errorMessage = L10n.text("Не удалось импортировать базу карт: ", "Unable to import chart database: ") + error.localizedDescription }
    }

    func importChartDatabase(from url: URL) throws {
        let result = try chartDatabase.importFile(at: url)
        reloadCharts(); section = .savedCharts
        databaseNotice = L10n.text("Добавлено: \(result.added). Обновлено: \(result.updated). Без изменений: \(result.unchanged).", "Added: \(result.added). Updated: \(result.updated). Unchanged: \(result.unchanged).")
    }

    func exportChartDatabase() {
        pauseTimeAnimation()
        let panel = NSSavePanel(); panel.allowedContentTypes = [.json]
        panel.title = L10n.text("Экспортировать базу карт", "Export chart database")
        panel.nameFieldStringValue = "AstraGlass-charts.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try exportChartDatabase(to: url)
            databaseNotice = L10n.text("База карт экспортирована.", "Chart database exported.")
        } catch { errorMessage = L10n.text("Не удалось экспортировать базу карт: ", "Unable to export chart database: ") + error.localizedDescription }
    }

    func exportChartDatabase(to url: URL) throws { try chartDatabase.export(to: url) }

    func selectInterpretationPack(_ pack: InterpretationPack) {
        guard InterpretationPack.available.contains(pack) else { return }
        do {
            let loaded = try InterpretationLibrary.load(pack)
            library = loaded; interpretationPack = pack
            UserDefaults.standard.set(pack.rawValue, forKey: "interpretationPack")
            selectedRecord = nil; libraryCategory = "Все"; librarySearch = ""
        } catch { errorMessage = error.localizedDescription }
    }

    func exportChart() {
        pauseTimeAnimation()
        let chart = SavedChart(title: title, place: place, input: input)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = chart.title + ".astraglass.json"
        panel.title = L10n.text("Сохранить карту")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(chart).write(to: url, options: .atomic)
        } catch { errorMessage = error.localizedDescription }
    }

    func open(secondary: Bool = false) {
        pauseTimeAnimation()
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false
        panel.title = secondary ? L10n.text("Открыть вторую карту") : L10n.text("Открыть карту")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let chart = try JSONDecoder().decode(SavedChart.self, from: Data(contentsOf: url))
            let item = try chartDatabase.save(chart)
            reloadCharts()
            openStoredChart(item, secondary: secondary)
        } catch { errorMessage = L10n.text("Не удалось открыть карту: ", "Unable to open chart: ") + error.localizedDescription }
    }

    func applyChart(_ chart: SavedChart, secondary: Bool = false) throws {
        guard chart.format == "AstraGlass.chart.v1" else { throw CocoaError(.fileReadCorruptFile) }
        try chart.input.validate()
        if secondary {
            secondaryInput = chart.input
            secondaryTitle = chart.title
            secondaryPlace = chart.place
        } else {
            title = chart.title
            place = chart.place
            input = chart.input
            showInspector = true
            calculate()
        }
    }

    func importLibrary(showLibrary: Bool = true) {
        pauseTimeAnimation()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .applicationBundle]
        panel.allowsMultipleSelection = false
        panel.title = L10n.text("Подключить тексты трактовок", "Connect interpretation texts")
        panel.message = L10n.text("Выберите interpretations.json или предыдущую личную копию AstraGlass.app со встроенными текстами.", "Choose interpretations.json or an earlier personal copy of AstraGlass.app with embedded texts.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try InterpretationLibrary.importFile(url)
            library = imported; selectedRecord = nil
            interpretationPack = .custom
            UserDefaults.standard.set(InterpretationPack.custom.rawValue, forKey: "interpretationPack")
            libraryCategory = "Все"
            librarySearch = ""
            if showLibrary { section = .library }
        } catch { errorMessage = L10n.text("Не удалось открыть тексты: ", "Unable to open texts: ") + error.localizedDescription }
    }

    func exportReport() {
        pauseTimeAnimation()
        guard !report.isEmpty else { return }
        let contents = report, name = reportTitle
        let panel = NSSavePanel(); panel.allowedContentTypes = [.plainText]; panel.nameFieldStringValue = name + ".txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try contents.write(to: url, atomically: true, encoding: .utf8) }
        catch { errorMessage = error.localizedDescription }
    }

    func runReport(options: [String]? = nil, name: String? = nil) {
        pauseTimeAnimation()
        invalidateReport()
        let chart = input
        let arguments = options ?? selectedReport.options(input: chart)
        reportTitle = name ?? L10n.text(selectedReport.rawValue)
        reportIsRunning = true
        reportTask = Task {
            do {
                let result = try await engine.report(chart, options: arguments, preferences: preferences)
                guard !Task.isCancelled else { return }
                report = result
                reportIsRunning = false
            } catch is CancellationError { }
            catch { if !Task.isCancelled { reportIsRunning = false; errorMessage = error.localizedDescription } }
        }
    }

    func runExpert() {
        do { runReport(options: try tokenizeArguments(expertOptions), name: L10n.text("Пользовательский отчёт")) }
        catch { errorMessage = error.localizedDescription }
    }
    func cancelReport() { reportTask?.cancel(); reportIsRunning = false }

    func runComparison(transit: Bool, debounce: Bool = false, selectEvent: TransitEvent? = nil) {
        pauseTimeAnimation()
        invalidateReport()
        let primary = input, other = secondaryInput, options = preferences
        reportTitle = transit ? L10n.text("Транзиты к натальной карте") : L10n.text("Синастрия")
        reportIsRunning = true
        reportTask = Task {
            do {
                if debounce { try await Task.sleep(for: .milliseconds(100)) }
                let result = try await engine.comparison(primary, secondary: other, transit: transit, preferences: options)
                guard !Task.isCancelled else { return }
                comparison = result; reportIsRunning = false
                if let event = selectEvent, section == .transits,
                    let aspect = result.aspects.first(where: {
                        $0.first == event.primaryID && $0.second == event.transitID && $0.kind == event.aspectID
                    }) { selectComparisonAspect(aspect) }
            } catch is CancellationError { }
            catch { if !Task.isCancelled { reportIsRunning = false; errorMessage = error.localizedDescription } }
        }
    }

    func runMonthlyTransits() {
        do {
            try secondaryInput.validate()
            var transit = Array(secondaryInput.arguments.prefix(9))
            transit[0] = "-qbt"
            // -t resets the transit zone and location to Astrolog's defaults.
            // Set the transit slot afterwards, preserving the natal chart.
            runReport(options: ["-t", String(secondaryInput.month), String(secondaryInput.year)] + transit,
                      name: L10n.text("Транзиты на месяц"))
        } catch { errorMessage = error.localizedDescription }
    }

    func renderGraphic() {
        invalidateGraphic()
        let chart = input, other = secondaryInput, kind = selectedGraphic
        let chartTitle = title, otherTitle = secondaryTitle
        let caption = kind.title + " · " + chartTitle + (kind.needsSecondary ? " · " + otherTitle : "")
        graphicIsRunning = true
        graphicTask = Task {
            do {
                let data = try await engine.renderGraphic(chart, kind: kind, secondary: other, preferences: preferences)
                guard !Task.isCancelled else { return }
                guard let image = NSImage(data: data) else { throw AstrologError.invalidOutput }
                graphicData = data; graphicImage = image
                graphicCaption = caption
                graphicExportName = kind.title
                graphicIsRunning = false
            } catch is CancellationError { }
            catch { if !Task.isCancelled { graphicIsRunning = false; errorMessage = error.localizedDescription } }
        }
    }
    func cancelGraphic() { graphicTask?.cancel(); graphicIsRunning = false }

    func exportGraphic() {
        guard let data = graphicData else { return }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.png, .bmp]
        panel.nameFieldStringValue = graphicExportName + ".png"
        panel.title = L10n.text("Сохранить график")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if url.pathExtension.lowercased() == "bmp" { try data.write(to: url, options: .atomic) }
            else {
                guard let bitmap = NSBitmapImageRep(data: data), let png = bitmap.representation(using: .png, properties: [:]) else { throw AstrologError.invalidOutput }
                try png.write(to: url, options: .atomic)
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func exportNativeChart(pdf: Bool) {
        pauseTimeAnimation()
        guard let snapshot = displaySnapshot else { return }
        let chartTitle = title
        let content = ChartExportPage(snapshot: snapshot, title: chartTitle, subtitle: place + " · " + dateSummary, system: calculationSummary)
        let panel = NSSavePanel(); panel.allowedContentTypes = pdf ? [.pdf] : [.png]
        panel.nameFieldStringValue = chartTitle + (pdf ? ".pdf" : ".png")
        panel.title = L10n.text("Сохранить карту")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        do {
            if pdf {
                try ChartPDFExporter.export(url: url, snapshot: snapshot, title: chartTitle,
                    subtitle: place + " · " + dateSummary, system: calculationSummary,
                    passages: exportPassages(for: snapshot))
            } else {
                guard let image = renderer.cgImage, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                try png.write(to: url, options: .atomic)
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func exportComparisonPDF() {
        pauseTimeAnimation()
        guard comparisonIsVisible, let result = comparison else { return }
        let primaryTitle = title, otherTitle = secondaryTitle
        let primarySubtitle = place + " · " + dateSummary
        let otherSubtitle = secondaryPlace + " · " + secondaryDateSummary
        let system = calculationSummary
        let panel = NSSavePanel(); panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = result.transit ? "AstraGlass-transits.pdf" : "AstraGlass-synastry.pdf"
        panel.title = L10n.text("Экспорт сравнения в PDF", "Export comparison as PDF")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ChartPDFExporter.exportComparison(url: url, result: result,
                primaryTitle: primaryTitle, primarySubtitle: primarySubtitle,
                secondaryTitle: otherTitle, secondarySubtitle: otherSubtitle, system: system)
        } catch { errorMessage = error.localizedDescription }
    }

    func exportTransitCalendar() {
        pauseTimeAnimation()
        guard section == .transits, let events = transitEvents, !events.isEmpty,
              !timelineIsRunning, !jumpIsRunning else { return }
        let namespace = (currentChartID ?? unsavedCalendarNamespace).uuidString
        let entries = events.compactMap { event -> TransitCalendar.Entry? in
            guard let definition = ChartPreferences.aspectDefinitions.first(where: { $0.id == event.aspectID }) else { return nil }
            let summary = AstroStyle.name(event.primaryID) + " · " + L10n.text(definition.name, definition.nameEN) + " · " + AstroStyle.name(event.transitID)
            let description = L10n.text("Приблизительный расчёт Astrolog: время уточняется при выборе события в AstraGlass. Это не прогноз событий жизни.", "Approximate Astrolog calculation: select the event in AstraGlass to refine its time. This is not a prediction of life events.")
            return TransitCalendar.Entry(uid: namespace + "-" + event.id + "@astraglass.local",
                date: event.candidate, summary: summary, description: description)
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .plainText]
        panel.nameFieldStringValue = "AstraGlass-transits-\(secondaryInput.year)-\(secondaryInput.month).ics"
        panel.title = L10n.text("Экспорт календаря транзитов", "Export transit calendar")
        panel.message = L10n.text("Сохранение локального файла с приблизительными моментами аспектов. События не добавляются в календарь автоматически.", "Save a local file with approximate aspect times. Events are not added to your calendar automatically.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try TransitCalendar.render(entries).write(to: url, options: .atomic) }
        catch { errorMessage = error.localizedDescription }
    }

    private func exportPassages(for chart: ChartSnapshot) -> [InterpretationRecord] {
        var records: [InterpretationRecord] = []
        for sign in Set(chart.positions.filter { !$0.isFixedStar }.map(\.sign)).sorted() { records += library?.forSign(index: sign) ?? [] }
        for planet in chart.positions { records += positionPassages(planet) }
        for (index, cusp) in chart.houseCusps.enumerated() { records += library?.forHouse(number: index + 1, sign: AstroStyle.sign(cusp)) ?? [] }
        for aspect in chart.aspects { records += aspectPassages(aspect) }
        var seen = Set<String>()
        return records.filter { seen.insert($0.id).inserted }
    }

    func openManual() {
        guard let url = Bundle.main.url(forResource: "Astrolog-Manual", withExtension: "htm") else { errorMessage = L10n.text("Справочник отсутствует в сборке приложения."); return }
        NSWorkspace.shared.open(url)
    }
}

enum ReportPreset: String, CaseIterable, Identifiable {
    case positions = "Положения планет", aspects = "Аспекты", midpoints = "Мидпойнты", influence = "Влияния", ephemeris = "Эфемериды на месяц", calendar = "Календарь", arabic = "Арабские части", stars = "Неподвижные звёзды", astrograph = "Астрокартография", help = "Справочник параметров"
    var id: String { rawValue }
    func options(input: ChartInput) -> [String] {
        switch self { case .positions: return ["-v"]; case .aspects: return ["-a", "-g"]; case .midpoints: return ["-m"]; case .influence: return ["-j"]; case .ephemeris: return ["-E"]; case .calendar: return ["-K"]; case .arabic: return ["-P"]; case .stars: return ["-U", "-v"]; case .astrograph: return ["-L"]; case .help: return ["-H"] }
    }
}

func houseSystemName(_ id: Int) -> String {
    let names = [L10n.text("Плацидус"), L10n.text("Кох"), L10n.text("Равнодомная"), L10n.text("Кампано"), L10n.text("Меридианная"), L10n.text("Региомонтан"), L10n.text("Порфирий"), L10n.text("Морин"), L10n.text("Топоцентрическая"), L10n.text("Алькабициус"), L10n.text("Крусинский"), L10n.text("Равнодомная (MC)"), L10n.text("Пуллен (S.Ratio)"), L10n.text("Пуллен (S.Delta)"), L10n.text("Целые знаки"), L10n.text("Ведическая"), L10n.text("Шрипати"), L10n.text("Горизонтальная"), "APC", L10n.text("Картер"), "Sunshine", L10n.text("Савар A"), L10n.text("Без домов"), L10n.text("Целые знаки (MC)"), L10n.text("Ведическая (MC)"), L10n.text("Равнодомная (сбаланс.)"), L10n.text("Целые знаки (сбаланс.)"), L10n.text("Ведическая (сбаланс.)"), L10n.text("Равнодомная (EP)"), L10n.text("Целые знаки (EP)"), L10n.text("Ведическая (EP)"), L10n.text("Равнодомная (Антивертекс)", "Equal (Antivertex)"), L10n.text("Целые знаки (Антивертекс)", "Whole signs (Antivertex)"), L10n.text("Ведическая (Антивертекс)", "Vedic (Antivertex)"), L10n.text("Порфирий (EP)"), L10n.text("Порфирий (Антивертекс)", "Porphyry (Antivertex)"), L10n.text("Пуллен (SR, EP)"), L10n.text("Пуллен (SR, Антивертекс)", "Pullen (SR, Antivertex)"), L10n.text("Пуллен (SD, EP)"), L10n.text("Пуллен (SD, Антивертекс)", "Pullen (SD, Antivertex)")]
    return names.indices.contains(id) ? names[id] : L10n.text("Система домов \(id)", "House system \(id)")
}

private func tokenizeArguments(_ text: String) throws -> [String] {
    var tokens: [String] = [], current = "", quote: Character?
    for c in text {
        if let q = quote { if c == q { quote = nil } else { current.append(c) } }
        else if c == "\"" || c == "'" { quote = c }
        else if c.isWhitespace { if !current.isEmpty { tokens.append(current); current = "" } }
        else { current.append(c) }
    }
    if quote != nil { throw CocoaError(.formatting) }
    if !current.isEmpty { tokens.append(current) }
    return tokens
}
