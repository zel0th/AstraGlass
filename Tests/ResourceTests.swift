import Foundation
import AppKit
import CoreText
import SwiftUI

@main @MainActor
struct ResourceTests {
    static func checkZodiacPairs() {
        let rulers = AstroStyle.signRulers.map { AstroStyle.glyph($0) }
        precondition(rulers == ["♂", "♀", "☿", "☽", "☉", "☿", "♀", "⯓", "♃", "♄", "♅", "♆"])
        precondition(rulers.count == AstroStyle.signGlyphs.count)
        let center = CGPoint(x: 410, y: 360)
        for diameter: CGFloat in [320, 420, 560, 900, 1600] {
            let radius = diameter * 0.452
            for asc in [0.0, 17.5, 90.0, 273.25, 359.9] {
                var targets: [CGRect] = []
                for index in rulers.indices {
                    let pair = ChartWheelGeometry.ZodiacPair(sign: index, asc: asc, radius: radius, center: center)
                    precondition(pair.rulerSize < pair.signSize)
                    precondition(!targets.contains { $0.intersects(pair.frame) }, "Adjacent signs must remain independently selectable")
                    targets.append(pair.frame)
                    let distance = hypot(pair.signCenter.x - pair.rulerCenter.x, pair.signCenter.y - pair.rulerCenter.y)
                    precondition(distance > (pair.signSize + pair.rulerSize) / 2, "Glyphs must be separate")
                    for (location, size) in [(pair.signCenter, pair.signSize), (pair.rulerCenter, pair.rulerSize)] {
                        precondition(pair.frame.contains(location))
                        let dx = location.x - center.x, dy = location.y - center.y
                        let r = hypot(dx, dy)
                        precondition(r - size / 2 > radius * ChartWheelGeometry.zodiacInner && r + size / 2 < radius)
                        let longitude = 180 + asc - atan2(dy, dx) * 180 / .pi
                        precondition(AstroStyle.sign(longitude) == index, "Each glyph belongs in its own sign sector")
                    }
                }
            }
        }
    }

    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let fontURL = root.appendingPathComponent("Resources/Fonts/AstraGlassAstrology.ttf")
        precondition(CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil))
        let font = AstroStyle.symbolNSFont(size: 24)
        precondition(font.fontName == "AstraGlassAstrology", "Must use the bundled symbol font")
        checkZodiacPairs()
        let text = (AstroStyle.planetGlyphs + AstroStyle.signGlyphs + ["℞", "☌", "☍", "□", "△", "✶", "∠"]).joined()
        let codes = Array(text.utf16); var glyphs = [CGGlyph](repeating: 0, count: codes.count)
        precondition(CTFontGetGlyphsForCharacters(font as CTFont, codes, &glyphs, codes.count) && !glyphs.contains(0), "No missing astrology glyphs")
        precondition(AstroStyle.glyph(10) == "⯓", "Traditional Pluto glyph")
        precondition(AstroStyle.objectColor(1) == Color.red && AstroStyle.objectColor(5) == Color.red)
        precondition(AstroStyle.objectColor(4) == Color.green && AstroStyle.objectColor(2) == Color.blue)
        for id in ChartPreferences.objectIDs { precondition(AstroStyle.objectColor(id) != Color.secondary) }
        precondition(AstroStyle.aspectColor(0) == .blue && AstroStyle.aspectColor(90) == .red && AstroStyle.aspectColor(120) == .green)
        let center = CGPoint(x: 300, y: 300)
        precondition(AstroStyle.glyph(11) == "⚷", "Chiron is the key glyph")
        precondition(AstroStyle.glyph(20) == "\u{E001}" && AstroStyle.glyph(21) == "\u{E002}")
        precondition(AstroStyle.objectColor(16) == AstroStyle.objectColor(17), "Nodes use the same Astrolog hue")
        let segment = ChartWheelGeometry.conjunctionSegment(CGPoint(x: 10, y: 20), CGPoint(x: 10, y: 50), inset: 9)
        precondition(segment.0 == CGPoint(x: 10, y: 29) && segment.1 == CGPoint(x: 10, y: 41))
        let close = ChartWheelGeometry.conjunctionSegment(.zero, CGPoint(x: 5, y: 0), inset: 9)
        precondition(close.0.x > 0 && close.0.x < close.1.x && close.1.x < 5)
        for index in 0..<12 {
            let start = Double(index * 30 + 350).truncatingRemainder(dividingBy: 360)
            let end = (start + 30).truncatingRemainder(dividingBy: 360)
            let sector = ChartWheelGeometry.houseSector(start: start, end: end, asc: 350, radius: 262, center: center)
            precondition(sector.contains(ChartWheelGeometry.point(start + 15, asc: 350, radius: 262 * 0.7, center: center)))
            precondition(!sector.contains(center))
            precondition(!sector.contains(ChartWheelGeometry.point(start + 15, asc: 350, radius: 262 * 0.95, center: center)))
            precondition(!sector.contains(ChartWheelGeometry.point(start + 35, asc: 350, radius: 262 * 0.7, center: center)))
        }
        precondition(AstroStyle.aspectColor(180) == Color(red: 0.72, green: 0.52, blue: 0.94))
        precondition(ChartWheelGeometry.houseOuter - ChartWheelGeometry.houseInner < 0.11)
        precondition(ChartWheelGeometry.houseOuter < ChartWheelGeometry.zodiacInner)
        // All glyph rectangles must be inside the houses, including a dense cluster
        // crossing Aries and the maximum supported number of bodies in two rows.
        let cluster = ChartPreferences.objectIDs.enumerated().map { index, id in
            PlanetPosition(id: id, longitude: (359.0 + Double(index) / 100).truncatingRemainder(dividingBy: 360), latitude: 0, speed: 1, house: 1)
        }
        for comparison in [false, true] {
            for secondary in [false, true] {
                let radius: CGFloat = 210
                let scale = max(0.8, radius / 262)
                let marks = ChartWheelGeometry.planetMarkers(positions: cluster, asc: 352, radius: radius, center: center, secondary: secondary, comparison: comparison)
                precondition(marks.count == cluster.count)
                let halfWidth = (comparison ? 11.0 : 11.5) * scale, halfHeight = (comparison ? 13.0 : 12.0) * scale
                for (id, mark) in marks {
                    for x in [-halfWidth, halfWidth] { for y in [-halfHeight, halfHeight] {
                        precondition(hypot(mark.x + x - center.x, mark.y + y - center.y) < radius * ChartWheelGeometry.houseInner)
                    } }
                    for (otherID, other) in marks where id != otherID {
                        if comparison {
                            precondition(abs(mark.x - other.x) >= 24 * scale - 0.001 || abs(mark.y - other.y) >= 28 * scale - 0.001, "Comparison labels must not overlap")
                        } else {
                            precondition(hypot(mark.x - other.x, mark.y - other.y) >= 30 * ChartWheelGeometry.natalGlyphScale(radius) - 0.001, "Natal markers must keep their spacing")
                        }
                    }
                }
            }
        }
        // A tight pair across 0° fans out symmetrically; an isolated body
        // does not move. Input ordering must not change the result.
        let pair = [(1, 359.0), (2, 1.0), (3, 180.0)].map {
            PlanetPosition(id: $0.0, longitude: $0.1, latitude: 0, speed: 1, house: 1)
        }
        let catalog = (84...133).map { PlanetPosition(id: $0, longitude: Double($0 - 84) * 7.2, latitude: 0, speed: 0, house: 1) }
        for comparison in [false, true] {
            for secondary in [false, true] {
                let stars = ChartWheelGeometry.starMarkers(positions: catalog, asc: 352, radius: 300, center: center,
                                                            secondary: secondary, comparison: comparison)
                precondition(stars.count == 50 && Set(stars.keys) == FixedStarCatalog.ids)
                precondition(stars == ChartWheelGeometry.starMarkers(positions: Array(catalog.reversed()), asc: 352, radius: 300, center: center,
                                                                     secondary: secondary, comparison: comparison))
                let lane = 300 * ChartWheelGeometry.starMarkerLane(secondary: secondary, comparison: comparison)
                for marker in stars.values { precondition(abs(hypot(marker.x - center.x, marker.y - center.y) - lane) < 0.001) }
                for (id, marker) in stars {
                    for (other, second) in stars where id != other {
                        precondition(hypot(marker.x - second.x, marker.y - second.y) >= 10.5 - 0.001)
                    }
                }
            }
        }
        let marks = ChartWheelGeometry.planetMarkers(positions: pair, asc: 0, radius: 300, center: center)
        precondition(marks == ChartWheelGeometry.planetMarkers(positions: Array(pair.reversed()), asc: 0, radius: 300, center: center))
        precondition(abs(marks[1]!.y + marks[2]!.y - 2 * center.y) < 0.001)
        precondition(hypot(marks[3]!.x - center.x - 300 * ChartWheelGeometry.natalMarkerLane, marks[3]!.y - center.y) < 0.001)
        var date = ChartInput(year: 2024, month: 1, day: 31, hour: 23, minute: 59)
        // Hit regions must partition unequal houses, including the Aries wrap,
        // and leave both the aspect field and zodiac band available to other buttons.
        let cusps = [352.0, 14, 39, 84, 128, 155, 172, 194, 219, 264, 308, 335]
        let sectors = cusps.indices.map { index in
            ChartWheelGeometry.houseSector(start: cusps[index], end: cusps[(index + 1) % 12], asc: 352, radius: 262, center: center)
        }
        for index in cusps.indices {
            let span = (cusps[(index + 1) % 12] - cusps[index] + 360).truncatingRemainder(dividingBy: 360)
            let number = ChartWheelGeometry.point(ChartWheelGeometry.houseMidpoint(cusps[index], cusps[(index + 1) % 12]), asc: 352, radius: 262 * ChartWheelGeometry.houseMiddle, center: center)
            precondition(sectors[index].contains(number), "House number must lie at the angular and radial center of its own sector")
            for fraction in [0.1, 0.5, 0.9] {
                let longitude = cusps[index] + span * fraction
                for lane in [0.69, 0.73, 0.77] {
                    let location = ChartWheelGeometry.point(longitude, asc: 352, radius: 262 * lane, center: center)
                    precondition(sectors.indices.filter { sectors[$0].contains(location) } == [index])
                }
                for lane in [0.5, 0.65, 0.81, 0.93] {
                    let location = ChartWheelGeometry.point(longitude, asc: 352, radius: 262 * lane, center: center)
                    precondition(sectors.allSatisfy { !$0.contains(location) })
                }
            }
        }
        date.setCalendarField(\.month, to: 2)
        precondition(date.day == 29 && date.hour == 23 && date.minute == 59)
        date.setCalendarField(\.year, to: 2025)
        precondition(date.day == 28)
        for (year, days) in [(1900, 28), (2000, 29), (1500, 29)] {
            date.setCalendarField(\.year, to: year)
            precondition(date.daysInMonth == days)
        }
        date.month = 4; date.day = 31
        precondition((try? date.validate()) == nil, "Imported invalid dates must be rejected, not silently clamped")
        precondition(InterpretationPack(rawValue: "txt3") == nil, "Retired collection must not be selectable")
        for id in 0..<40 { precondition(!houseSystemDescription(id).isEmpty) }
        let corpusURL = root.appendingPathComponent("Resources/interpretations.json")
        if FileManager.default.fileExists(atPath: corpusURL.path) {
            let library = try InterpretationLibrary(url: corpusURL)
            precondition(library.sources.count == 4 && library.records.count == 823)
            precondition(library.records.allSatisfy { InterpretationLibrary.isRussianText($0.body) })
            precondition(!library.forPlanet(id: 1, sign: 9, house: 10).isEmpty)
            for house in 1...12 {
                for sign in 0..<12 { precondition(!library.forHouse(number: house, sign: sign).isEmpty) }
            }
            print("Podvodny: 823 sections / 4 sources; retired collection unavailable")
        }
        print("Resources: 12 sign/ruler pairs at 5 sizes and 5 rotations, bundled glyphs, object/aspect colors, conjunction line geometry, 12 exclusive house hit regions, calendar transitions, 40 house-system descriptions verified")
    }
}
