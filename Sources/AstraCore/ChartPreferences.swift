import Foundation

/// Astrolog IDs remain stable across interface languages and saved settings.
public struct ChartPreferences: Codable, Equatable, Sendable {
    public var enabledObjects: Set<Int>
    public var enabledAspects: Set<Int>
    /// Independent, opt-in native fixed-star layer. Existing preferences decode off.
    public var showsFixedStars: Bool
    public var enabledStars: Set<Int>
    public var starOrb: Double
    public init(enabledObjects: Set<Int> = Set(1...10).union([16, 17]), enabledAspects: Set<Int> = Set(1...5),
                showsFixedStars: Bool = false, enabledStars: Set<Int> = FixedStarCatalog.ids, starOrb: Double = 1) {
        self.enabledObjects = enabledObjects; self.enabledAspects = enabledAspects
        self.showsFixedStars = showsFixedStars; self.enabledStars = enabledStars; self.starOrb = starOrb
    }
    private enum CodingKeys: String, CodingKey { case enabledObjects, enabledAspects, showsFixedStars, enabledStars, starOrb }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(enabledObjects: try values.decode(Set<Int>.self, forKey: .enabledObjects),
                  enabledAspects: try values.decode(Set<Int>.self, forKey: .enabledAspects),
                  showsFixedStars: try values.decodeIfPresent(Bool.self, forKey: .showsFixedStars) ?? false,
                  enabledStars: try values.decodeIfPresent(Set<Int>.self, forKey: .enabledStars) ?? FixedStarCatalog.ids,
                  starOrb: try values.decodeIfPresent(Double.self, forKey: .starOrb) ?? 1)
    }
    public var activeStarIDs: Set<Int> { showsFixedStars ? enabledStars.intersection(FixedStarCatalog.ids) : [] }
    public var visibleObjectIDs: Set<Int> { enabledObjects.intersection(Self.objectIDs).union(activeStarIDs) }

    public static let defaults = ChartPreferences()
    public static let objectIDs = Array(1...21)
    public static let supportedObjectIDs = objectIDs
    public static let majorAspectIDs = Set(1...5)
    public static let minorAspectIDs = Set(6...24)
    public struct AspectDefinition: Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let nameEN: String
        public let angle: Double
        public var nameRU: String { name }
        public var isMajor: Bool { id <= 5 }
    }
    public static let aspectDefinitions: [AspectDefinition] = {
        let names = ["Соединение", "Оппозиция", "Квадрат", "Трин", "Секстиль", "Квинконс", "Полусекстиль", "Полуквадрат", "Полутораквадрат", "Квинтиль", "Биквинтиль", "Полуквинтиль", "Септиль", "Новиль", "Биновиль", "Бисептиль", "Трисептиль", "Квадроновиль", "Тридециль", "Ундециль", "Биундециль", "Триундециль", "Квадроундециль", "Квинтаундециль"]
        let english = ["Conjunction", "Opposition", "Square", "Trine", "Sextile", "Quincunx", "Semisextile", "Semisquare", "Sesquisquare", "Quintile", "Biquintile", "Semiquintile", "Septile", "Novile", "Binovile", "Biseptile", "Triseptile", "Quadranovile", "Tridecile", "Undecile", "Biundecile", "Triundecile", "Quadriundecile", "Quinqueundecile"]
        let angles: [Double] = [0,180,90,120,60,150,30,45,135,72,144,36,360.0/7,40,80,720.0/7,1080.0/7,160,108,360.0/11,720.0/11,1080.0/11,1440.0/11,1800.0/11]
        return names.indices.map { AspectDefinition(id:$0+1, name:names[$0], nameEN:english[$0], angle:angles[$0]) }
    }()
    public var normalized: ChartPreferences {
        ChartPreferences(enabledObjects: enabledObjects.intersection(Self.objectIDs), enabledAspects: enabledAspects.intersection(1...24),
            showsFixedStars: showsFixedStars, enabledStars: enabledStars.intersection(FixedStarCatalog.ids),
            starOrb: FixedStarCatalog.normalizedOrb(starOrb))
    }
    /// Legacy report/graphic/transit search switches keep their existing
    /// behavior. Only callers of the typed native chart request the star layer.
    public func engineArguments(keepPrincipalPlanets: Bool = false, includeFixedStars: Bool = false) -> [String] {
        let options = normalized
        let objects = keepPrincipalPlanets ? options.enabledObjects.union(1...10) : options.enabledObjects
        let ids = objects.union(includeFixedStars ? options.activeStarIDs : []).sorted().map(String.init)
        var result = ["_u8"]
        result += ["-R0"] + ids + ["-RT0"] + ids
        result += ["-RA0"] + options.enabledAspects.sorted().map(String.init)
        return result
    }
    public func applying(to snapshot: ChartSnapshot) -> ChartSnapshot {
        let options = normalized
        let visible = options.visibleObjectIDs
        let positions = snapshot.positions.filter { visible.contains($0.id) }
        // Planet/point aspects retain the engine's exact grid and settings.
        // The native fixed-star layer deliberately uses only ecliptic longitude
        // conjunctions at its selected orb (not Astrolog's looser planet orbs).
        var aspects = snapshot.aspects.filter {
            options.enabledObjects.contains($0.first) && options.enabledObjects.contains($0.second) && options.enabledAspects.contains($0.kind)
        }
        if options.enabledAspects.contains(1) {
            aspects += FixedStarCatalog.conjunctions(positions: positions, orb: options.starOrb)
        }
        return ChartSnapshot(engine:snapshot.engine, julianDay:snapshot.julianDay,
            positions:positions, houseCusps:snapshot.houseCusps, aspects:aspects,
            unavailableObjects:snapshot.unavailableObjects.filter { visible.contains($0) }, rawReport:snapshot.rawReport, ascendant:snapshot.ascendant, midheaven:snapshot.midheaven)
    }
}

/// The 50 stable standard catalog entries of Astrolog 8.00 (not its separate
/// extended star list). M31, the Galactic Center and Great Attractor are
/// special/extended objects, not individual stars. IDs and engine spelling
/// follow `szObjName[starLo...starHi]` in the bundled upstream source.
public enum FixedStarCatalog {
    public struct Definition: Identifiable, Sendable {
        public let id: Int
        public let engineName: String
        public let russian: String
        public let english: String
        public var name: String { L10n.text(russian, english) }
        public var isSpecialPoint: Bool { id == 130 || id >= 132 }
    }
    public static let entries: [Definition] = {
        let names: [(String, String, String)] = [
            ("Sirius", "Сириус", "Sirius"), ("Canopus", "Канопус", "Canopus"), ("Rigil Kent.", "Ригель Кентавра", "Rigil Kentaurus"),
            ("Arcturus", "Арктур", "Arcturus"), ("Vega", "Вега", "Vega"), ("Capella", "Капелла", "Capella"),
            ("Rigel", "Ригель", "Rigel"), ("Procyon", "Процион", "Procyon"), ("Betelgeuse", "Бетельгейзе", "Betelgeuse"),
            ("Achernar", "Ахернар", "Achernar"), ("Agena", "Агена (Хадар)", "Agena (Hadar)"), ("Altair", "Альтаир", "Altair"),
            ("Acrux", "Акрукс", "Acrux"), ("Aldebaran", "Альдебаран", "Aldebaran"), ("Antares", "Антарес", "Antares"),
            ("Spica", "Спика", "Spica"), ("Pollux", "Поллукс", "Pollux"), ("Fomalhaut", "Фомальгаут", "Fomalhaut"),
            ("Deneb", "Денеб", "Deneb"), ("Becrux", "Бекрукс (Мимоза)", "Becrux (Mimosa)"), ("Regulus", "Регул", "Regulus"),
            ("Adara", "Адара", "Adara"), ("Castor", "Кастор", "Castor"), ("Shaula", "Шаула", "Shaula"),
            ("Bellatrix", "Беллатрикс", "Bellatrix"), ("Gacrux", "Гакрукс", "Gacrux"), ("Alnath", "Эльнат", "Alnath"),
            ("Alnilam", "Альнилам", "Alnilam"), ("Miaplacidus", "Миаплацидус", "Miaplacidus"), ("Alnair", "Альнаир", "Alnair"),
            ("Alioth", "Алиот", "Alioth"), ("Dubhe", "Дубхе", "Dubhe"), ("Wezen", "Везен", "Wezen"),
            ("Kaus Austr.", "Каус Аустралис", "Kaus Australis"), ("Alkaid", "Алькаид", "Alkaid"), ("Sargas", "Саргас", "Sargas"),
            ("Menkalinan", "Менкалинан", "Menkalinan"), ("Peacock", "Пикок", "Peacock"), ("Alhena", "Альхена", "Alhena"),
            ("Avior", "Авиор", "Avior"), ("Murzim", "Мурзим", "Murzim"), ("Alphard", "Альфард", "Alphard"),
            ("Polaris", "Полярная", "Polaris"), ("Algol", "Алголь", "Algol"), ("Suhail", "Сухайль", "Suhail"),
            ("Alcyone", "Альциона", "Alcyone"), ("Andromeda", "Галактика Андромеды (M31)", "Andromeda Galaxy (M31)"),
            ("Zeta Retic.", "Дзета Сетки", "Zeta Reticuli"), ("Galactic C.", "Центр Галактики", "Galactic Center"),
            ("Great Attr.", "Великий аттрактор", "Great Attractor")
        ]
        return names.enumerated().map { Definition(id: 84 + $0.offset, engineName: $0.element.0, russian: $0.element.1, english: $0.element.2) }
    }()
    public static let ids = Set(84...133)
    public static func contains(_ id: Int) -> Bool { (84...133).contains(id) }
    public static func definition(_ id: Int) -> Definition? { contains(id) ? entries[id - 84] : nil }
    public static func normalizedOrb(_ orb: Double) -> Double { orb.isFinite ? min(3, max(0.1, orb)) : 1 }

    public static func distance(_ a: Double, _ b: Double) -> Double {
        let difference = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(difference, 360 - difference)
    }
    private static func valid(_ position: PlanetPosition) -> Bool {
        position.longitude.isFinite && (0..<360).contains(position.longitude)
    }
    private static func body(_ position: PlanetPosition) -> Bool { (1...21).contains(position.id) && valid(position) }
    private static func star(_ position: PlanetPosition) -> Bool { contains(position.id) && valid(position) }

    /// Same-chart pairs always put the enabled body first. Separation is the
    /// absolute angular distance in ecliptic longitude, not a physical 3D angle.
    public static func conjunctions(positions: [PlanetPosition], orb: Double) -> [ChartAspect] {
        let stars = positions.filter(star), bodies = positions.filter(body), limit = normalizedOrb(orb)
        var result: [ChartAspect] = []
        for first in bodies {
            for second in stars {
                let separation = distance(first.longitude, second.longitude)
                if separation <= limit { result.append(ChartAspect(first: first.id, second: second.id, kind: 1, angle: 0, orb: separation)) }
            }
        }
        return ordered(result)
    }

    /// Directed comparison: first belongs to primary, second to secondary.
    /// Never star-star or planet-planet here; the latter comes from Astrolog.
    public static func comparisonConjunctions(primary: [PlanetPosition], secondary: [PlanetPosition], orb: Double) -> [ChartAspect] {
        let limit = normalizedOrb(orb)
        var result: [ChartAspect] = []
        for first in primary {
            for second in secondary {
                guard (body(first) && star(second)) || (star(first) && body(second)) else { continue }
                let separation = distance(first.longitude, second.longitude)
                if separation <= limit { result.append(ChartAspect(first: first.id, second: second.id, kind: 1, angle: 0, orb: separation)) }
            }
        }
        return ordered(result)
    }
    private static func ordered(_ aspects: [ChartAspect]) -> [ChartAspect] {
        aspects.sorted { lhs, rhs in lhs.orb == rhs.orb ? lhs.id < rhs.id : lhs.orb < rhs.orb }
    }
}
