import Foundation

/// Astrolog returns a candidate interpolated inside one search segment. The
/// chart is minute-granular; a selected row is refined on actual ephemerides.
struct TransitEvent: Identifiable, Hashable, Sendable {
    let primaryID: Int
    let transitID: Int
    let aspectID: Int
    let candidate: Date
    let localInput: ChartInput
    var id: String { "\(primaryID)-\(transitID)-\(aspectID)-\(candidate.timeIntervalSinceReferenceDate)" }
}

enum TransitTimelineError: LocalizedError {
    case unavailable
    var errorDescription: String? {
        L10n.text("Не удалось подтвердить точный момент аспекта с точностью до минуты.", "The aspect's exact moment could not be verified to the nearest minute.")
    }
}

extension AstrologEngine {
    /// Find candidates in the selected civil month. Astrolog searches at a
    /// fixed offset, so include adjacent days when a zone follows IANA rules;
    /// convert each candidate back to the actual historical local clock.
    func transitEvents(_ primary: ChartInput, secondary: ChartInput,
                       preferences: ChartPreferences) async throws -> [TransitEvent] {
        guard secondary.year >= 1583 else { throw CivilTimeError.unsupportedCalendar }
        guard !preferences.enabledObjects.isEmpty, !preferences.enabledAspects.isEmpty else { return [] }
        var first = secondary
        first.day = 1; first.hour = 0; first.minute = 0; first.usesAutomaticTimeZone = false
        var reports: [(ChartInput, Bool)] = [(first, false)]
        if secondary.usesAutomaticTimeZone == true {
            if let previous = try? ChartTimeNavigation.advance(first, step: .day, direction: -1), previous.year >= 1583 {
                reports.insert((previous, true), at: 0)
            }
            if let next = try? ChartTimeNavigation.advance(first, step: .month, direction: 1) {
                reports.append((next, true))
            }
        }
        var events = [TransitEvent]()
        for (search, dayOnly) in reports {
            try Task.checkCancellation()
            let output = try await transitCandidateReport(primary, search: search, preferences: preferences, dayOnly: dayOnly)
            guard output.contains("ASTRAGLASS_TRANSIT_END") else { throw AstrologError.invalidOutput }
            guard !output.contains("Too many transits found.") else { throw AstrologError.excessiveOutput }
            let lines = output.split(whereSeparator: \.isNewline)
            for line in lines where line.hasPrefix("ASTRAGLASS_TRANSIT ") {
                try Task.checkCancellation()
                let fields = line.split(separator: " ")
                guard fields.count == 8, let year = Int(fields[1]), let month = Int(fields[2]),
                      let day = Int(fields[3]), let hours = Double(fields[4]), hours.isFinite,
                      hours >= 0 && hours < 24, let natalID = Int(fields[5]), let movingID = Int(fields[6]),
                      let aspectID = Int(fields[7]) else { throw AstrologError.invalidOutput }
                guard preferences.enabledObjects.contains(natalID), preferences.enabledObjects.contains(movingID),
                      preferences.enabledAspects.contains(aspectID) else { continue }
                var wall = search
                wall.year = year; wall.month = month; wall.day = day
                wall.hour = 0; wall.minute = 0
                // At an interval edge the engine may print day=month length+1.
                // Normalize precisely at the following midnight.
                if wall.day == wall.daysInMonth + 1 {
                    wall.day -= 1
                    wall = try ChartTimeNavigation.advance(wall, step: .day, direction: 1)
                }
                let instant = try ChartTimeNavigation.instant(wall).addingTimeInterval(hours * 3600)
                let local = try CivilTimeResolver.input(at: instant, template: secondary)
                guard local.year == secondary.year && local.month == secondary.month else { continue }
                events.append(TransitEvent(primaryID: natalID, transitID: movingID, aspectID: aspectID,
                    candidate: instant, localInput: local))
            }
        }
        // Adjacent-day overlap can include the same event printed by two searches.
        let ordered = events.sorted { $0.candidate < $1.candidate }
        var unique = [TransitEvent]()
        for item in ordered {
            if !unique.suffix(100).contains(where: {
                abs($0.candidate.timeIntervalSince(item.candidate)) < 60 &&
                $0.primaryID == item.primaryID && $0.transitID == item.transitID && $0.aspectID == item.aspectID
            }) { unique.append(item) }
        }
        return unique
    }

    /// A click does not blindly trust the interpolation. Recalculate both real
    /// positions, bracket the crossing and pick the closest of the two civil
    /// minutes. The monthly search divides at most 31 days into 2880 pieces
    /// (15.5 min), so ±20 minutes covers the original search segment.
    func refineTransit(_ event: TransitEvent, primary: ChartInput, secondary: ChartInput,
                       preferences: ChartPreferences) async throws -> ChartInput {
        guard let angle = ChartPreferences.aspectDefinitions.first(where: { $0.id == event.aspectID })?.angle else {
            throw TransitTimelineError.unavailable
        }
        let natalSnapshot = try await calculate(primary, preferences: preferences)
        guard let natal = natalSnapshot.positions.first(where: { $0.id == event.primaryID }) else {
            throw TransitTimelineError.unavailable
        }
        var reference = secondary
        reference.houseSystem = primary.houseSystem; reference.sidereal = primary.sidereal
        reference.usesAutomaticTimeZone = false
        let fixed = reference
        let seed = try CivilTimeResolver.input(at: event.candidate, template: fixed)
        let epoch = try ChartTimeNavigation.instant(seed)
        func wrapped(_ distance: Double) -> Double {
            let v = distance.truncatingRemainder(dividingBy: 360)
            return v < -180 ? v + 360 : v > 180 ? v - 360 : v
        }
        let initial = try await transitLongitude(body: event.transitID, epoch: epoch, minuteOffset: 0, fixed: fixed, preferences: preferences)
        let a = natal.longitude + angle, b = natal.longitude - angle
        let target = abs(wrapped(initial - a)) <= abs(wrapped(initial - b)) ? a : b
        var lo = -20, hi = 20
        var left = wrapped(try await transitLongitude(body: event.transitID, epoch: epoch, minuteOffset: lo, fixed: fixed, preferences: preferences) - target)
        var right = wrapped(try await transitLongitude(body: event.transitID, epoch: epoch, minuteOffset: hi, fixed: fixed, preferences: preferences) - target)
        // Reject a wrong candidate, or a wrap discontinuity instead of a crossing.
        guard abs(left) < 30, abs(right) < 30, left * right <= 0 else { throw TransitTimelineError.unavailable }
        while hi - lo > 1 {
            try Task.checkCancellation()
            let mid = (lo + hi) / 2
            let value = wrapped(try await transitLongitude(body: event.transitID, epoch: epoch, minuteOffset: mid, fixed: fixed, preferences: preferences) - target)
            if left * value <= 0 { hi = mid; right = value }
            else { lo = mid; left = value }
        }
        let best = abs(left) <= abs(right) ? lo : hi
        let jump = try CivilTimeResolver.input(at: epoch.addingTimeInterval(Double(best) * 60), template: secondary)
        // Check the actual minute shown to the user, including DST conversion.
        var verified = jump
        verified.houseSystem = primary.houseSystem; verified.sidereal = primary.sidereal
        let verification = try await calculate(verified, preferences: preferences)
        guard let position = verification.positions.first(where: { $0.id == event.transitID }) else {
            throw TransitTimelineError.unavailable
        }
        let error = abs(wrapped(position.longitude - target))
        // An ordinary nearest-minute crossing is at most half a minute's
        // motion. Historical offset rounding may add up to 30 seconds.
        guard error <= abs(right - left) + 0.000001 else { throw TransitTimelineError.unavailable }
        return jump
    }
    private func transitLongitude(body: Int, epoch: Date, minuteOffset: Int, fixed: ChartInput,
                                  preferences: ChartPreferences) async throws -> Double {
        try Task.checkCancellation()
        let point = try CivilTimeResolver.input(at: epoch.addingTimeInterval(Double(minuteOffset) * 60), template: fixed)
        let chart = try await calculate(point, preferences: preferences)
        guard let position = chart.positions.first(where: { $0.id == body }) else {
            throw TransitTimelineError.unavailable
        }
        return position.longitude
    }
}
