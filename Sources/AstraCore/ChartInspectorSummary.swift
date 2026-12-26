import Foundation

/// Data for the native natal chart inspector only. This describes the visible
/// objects in AstraGlass (including enabled points), not Astrolog's independent
/// legacy graphic sidebar counts.
struct ChartInspectorSummaryData {
    struct HouseCusp: Identifiable {
        let id: Int
        let longitude: Double
    }

    let input: ChartInput
    let place: String
    let engine: String
    let julianDay: Double
    let positions: [PlanetPosition]
    let fixedStarCount: Int
    let cusps: [HouseCusp]
    let elements: [Int]       // fire, earth, air, water
    let modalities: [Int]     // cardinal, fixed, mutable
    let polarities: [Int]     // yang, yin
    let houseQualities: [Int] // angular, succedent, cadent

    init(input: ChartInput, place: String, snapshot: ChartSnapshot) {
        self.input = input
        self.place = place
        engine = snapshot.engine
        julianDay = snapshot.julianDay
        let visible = snapshot.positions.filter {
            Self.validLongitude($0.longitude) && $0.latitude.isFinite && $0.speed.isFinite
        }
        fixedStarCount = visible.filter(\.isFixedStar).count
        // Keep the compact planet/point distribution comparable when the
        // optional 50-entry star layer is enabled; stars have their own table.
        positions = visible.filter { !$0.isFixedStar }
        cusps = snapshot.houseCusps.prefix(12).enumerated().compactMap { index, longitude in
            Self.validLongitude(longitude) ? HouseCusp(id: index + 1, longitude: longitude) : nil
        }
        var elements = [0, 0, 0, 0], modalities = [0, 0, 0], polarities = [0, 0], houses = [0, 0, 0]
        for position in positions {
            let sign = position.sign
            elements[sign % 4] += 1
            modalities[sign % 3] += 1
            polarities[sign % 2] += 1
            if (1...12).contains(position.house) {
                houses[(position.house - 1) % 3] += 1
            }
        }
        self.elements = elements
        self.modalities = modalities
        self.polarities = polarities
        houseQualities = houses
    }

    private static func validLongitude(_ value: Double) -> Bool {
        value.isFinite && value >= 0 && value < 360
    }

    /// The lower pane retains at least 48% of the available inspector height
    /// in an ordinary chart, or 56% when displaying an interpretation.
    static func contentHeight(availableHeight: CGFloat, measuredHeight: CGFloat,
                              headerHeight: CGFloat, showingDetail: Bool) -> CGFloat {
        let limit = max(0, availableHeight * (showingDetail ? 0.44 : 0.52) - headerHeight)
        return min(limit, max(0, measuredHeight))
    }
}
