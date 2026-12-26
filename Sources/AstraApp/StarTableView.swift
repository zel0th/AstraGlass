import SwiftUI

/// The research catalog is deliberately independent of the visible star layer.
/// No interpretation text is supplied by the calculation engine.
struct StarTableView: View {
    enum Mode: String, CaseIterable { case conjunctions, positions }
    enum Order: String, CaseIterable { case name, longitude, magnitude, house }
    @ObservedObject var model: WorkspaceModel
    @StoredState private var mode: Mode = .conjunctions
    @StoredState private var order: Order = .name
    @StoredState private var query = ""

    private func matches(_ id: Int) -> Bool {
        let filter = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !filter.isEmpty else { return true }
        if let definition = FixedStarCatalog.definition(id) {
            return [definition.russian, definition.english, definition.engineName].contains { $0.localizedCaseInsensitiveContains(filter) }
        }
        return AstroStyle.name(id).localizedCaseInsensitiveContains(filter)
    }

    private var positions: [PlanetPosition] {
        model.starStudyPositions.filter { matches($0.id) }.sorted { a, b in
            switch order {
            case .name:
                let comparison = AstroStyle.name(a.id).localizedStandardCompare(AstroStyle.name(b.id))
                return comparison == .orderedSame ? a.id < b.id : comparison == .orderedAscending
            case .longitude: return a.longitude == b.longitude ? a.id < b.id : a.longitude < b.longitude
            case .magnitude:
                let first = a.magnitude ?? .infinity, second = b.magnitude ?? .infinity
                return first == second ? a.id < b.id : first < second
            case .house:
                let first = (1...12).contains(a.house) ? a.house : 13
                let second = (1...12).contains(b.house) ? b.house : 13
                return first == second ? a.longitude < b.longitude : first < second
            }
        }
    }
    private var conjunctions: [ChartAspect] {
        model.starStudyConjunctions.filter { matches($0.first) || matches($0.second) }
    }
    private var byID: [Int: PlanetPosition] {
        Dictionary(model.starStudyPositions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
    private var orb: Binding<Double> {
        Binding(get: { FixedStarCatalog.normalizedOrb(model.preferences.starOrb) }, set: { value in
            var options = model.preferences
            options.starOrb = FixedStarCatalog.normalizedOrb((value * 10).rounded() / 10)
            model.preferences = options
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeading(eyebrow: L10n.text("Исследование"), title: L10n.text("Звёзды"),
                           subtitle: L10n.text("50 объектов стандартного каталога Astrolog: неподвижные звёзды и особые точки.",
                                               "50 entries in Astrolog’s standard catalog: fixed stars and special points."))
            Picker(L10n.text("Режим", "Mode"), selection: $mode) {
                Text(L10n.text("Соединения")).tag(Mode.conjunctions)
                Text(L10n.text("Все положения")).tag(Mode.positions)
            }.pickerStyle(.segmented).labelsHidden()
            HStack(spacing: 10) {
                TextField(L10n.text("Поиск по названию"), text: $query)
                    .textFieldStyle(.roundedBorder).accessibilityLabel(L10n.text("Поиск по названию"))
                if mode == .positions {
                    Picker(L10n.text("Сортировка"), selection: $order) {
                        Text(L10n.text("Название")).tag(Order.name)
                        Text(L10n.text("Долгота")).tag(Order.longitude)
                        Text(L10n.text("Звёздная величина")).tag(Order.magnitude)
                        Text(L10n.text("Дом")).tag(Order.house)
                    }.fixedSize()
                } else {
                    Stepper(value: orb, in: 0.1...3.0, step: 0.1) {
                        Text(String(format: L10n.text("Орбис %.1f°", "Orb %.1f°"), orb.wrappedValue))
                            .monospacedDigit()
                    }.fixedSize()
                }
            }
            if model.starStudyIsRunning {
                ProgressView(L10n.text("Рассчитываем звёзды")).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = model.starStudyError {
                VStack(spacing: 15) {
                    EmptyPanel(title: L10n.text("Не удалось рассчитать звёзды"), description: error, symbol: "exclamationmark.triangle")
                    Button(L10n.text("Пересчитать")) { model.calculateStarStudy() }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.starStudy != nil {
                if mode == .conjunctions {
                    if conjunctions.isEmpty {
                        EmptyPanel(title: L10n.text("Нет соединений со звёздами"),
                                   description: L10n.text("Измените орбис, поиск или список включённых планет и точек.",
                                                          "Adjust the orb, search, or enabled planets and points."), symbol: "star")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else { conjunctionTable }
                    Text(L10n.text("Соединения с включёнными планетами и точками по эклиптической долготе, от самых точных. Не включают пары звезда–звезда.",
                                   "Ecliptic-longitude conjunctions with enabled planets and points, closest first. Star–star pairs are excluded."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    if positions.isEmpty {
                        EmptyPanel(title: L10n.text("Нет подходящих объектов"), description: L10n.text("Измените поиск."), symbol: "magnifyingglass")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else { positionTable }
                    Text(L10n.text("Звёздная величина — из каталога движка; тире означает отсутствие данных.",
                                   "Magnitude is supplied by the engine catalog; a dash means unavailable."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                footer
            } else {
                EmptyPanel(title: L10n.text("Звёзды ещё не рассчитаны"),
                           description: L10n.text("Запустите расчёт карты."), symbol: "star")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.padding(28)
    }

    private var conjunctionTable: some View {
        Table(conjunctions, selection: Binding<String?>(get: { model.selectedStudyConjunction?.id }, set: { id in
            if let aspect = conjunctions.first(where: { $0.id == id }) { model.selectStudyConjunction(aspect) }
        })) {
            TableColumn(L10n.text("Звезда")) { aspect in starLabel(aspect.second) }.width(min: 120, ideal: 180)
            TableColumn(L10n.text("Планета или точка")) { aspect in
                HStack(spacing: 6) { Text(AstroStyle.glyph(aspect.first)).font(AstroStyle.symbolFont(size: 17)).foregroundStyle(AstroStyle.objectColor(aspect.first)); Text(AstroStyle.name(aspect.first)) }
            }.width(min: 100, ideal: 130)
            TableColumn(L10n.text("Орбис")) { aspect in Text(String(format: "%.3f°", aspect.orb)).monospacedDigit() }.width(min: 64, ideal: 80)
            TableColumn(L10n.text("Положение")) { aspect in
                if let p = byID[aspect.second] { zodiac(p) } else { Text("—") }
            }.width(min: 90, ideal: 115)
        }.alternatingRowBackgrounds(.enabled)
    }

    private var positionTable: some View {
        Table(positions, selection: Binding<Int?>(get: { model.selectedStudyStar }, set: { if let id = $0 { model.selectStudyStar(id) } })) {
            TableColumn(L10n.text("Звезда")) { p in starLabel(p.id) }.width(min: 125, ideal: 180)
            TableColumn(L10n.text("Положение")) { p in zodiac(p) }.width(min: 90, ideal: 115)
            TableColumn(L10n.text("Широта")) { p in Text(String(format: "%+.2f°", p.latitude)).monospacedDigit() }.width(min: 70, ideal: 78)
            TableColumn(L10n.text("Величина")) { p in Text(p.magnitude.map { String(format: "%.2f", $0) } ?? "—").monospacedDigit() }.width(min: 58, ideal: 75)
            TableColumn(L10n.text("Дом")) { p in Text((1...12).contains(p.house) ? String(p.house) : "—").monospacedDigit() }.width(36)
        }.alternatingRowBackgrounds(.enabled)
    }

    private func starLabel(_ id: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: FixedStarCatalog.definition(id)?.isSpecialPoint == true ? "scope" : "star.fill")
                .foregroundStyle(AstroStyle.objectColor(id)).font(.caption)
            Text(AstroStyle.name(id)).lineLimit(1).help(FixedStarCatalog.definition(id)?.engineName ?? AstroStyle.name(id))
        }
    }
    private func zodiac(_ position: PlanetPosition) -> some View {
        HStack(spacing: 5) {
            Text(AstroStyle.signGlyphs[position.sign]).font(AstroStyle.symbolFont(size: 15)).foregroundStyle(AstroStyle.elementColors[position.sign % 4])
            Text(AstroStyle.position(position.longitude)).monospacedDigit()
        }.help(AstroStyle.signNames[position.sign])
    }
    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.text("Рассчитано: \(model.starStudyPositions.count) из 50 · соединений: \(model.starStudyConjunctions.count)",
                           "Calculated: \(model.starStudyPositions.count) of 50 · conjunctions: \(model.starStudyConjunctions.count)"))
                .font(.caption).foregroundStyle(.secondary)
            let missing = (model.starStudy?.unavailableObjects ?? []).filter(FixedStarCatalog.contains)
            if !missing.isEmpty {
                Text(L10n.text("Нет данных: ", "Unavailable: ") + missing.map(AstroStyle.name).joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
