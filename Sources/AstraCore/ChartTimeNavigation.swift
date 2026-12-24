import Foundation

enum ChartTimeStep: String, CaseIterable, Identifiable, Sendable {
    case minute, hour, day, month
    var id: String { rawValue }
    var title: String {
        switch self {
        case .minute: L10n.text("Минута", "Minute")
        case .hour: L10n.text("Час", "Hour")
        case .day: L10n.text("Сутки", "Day")
        case .month: L10n.text("Месяц", "Month")
        }
    }
}

enum ChartAnimationSpeed: Int, CaseIterable, Identifiable, Sendable {
    case slow = 1, normal = 2, fast = 4
    var id: Int { rawValue }
    var interval: Duration { .milliseconds(1000 / rawValue) }
    var title: String {
        switch self {
        case .slow: L10n.text("1 шаг/с", "1 step/s")
        case .normal: L10n.text("2 шага/с", "2 steps/s")
        case .fast: L10n.text("4 шага/с", "4 steps/s")
        }
    }
}

/// Minutes and hours advance elapsed time; civil days/months retain the wall
/// clock. Fixed-offset charts use Astrolog's own historical calendar.
enum ChartTimeNavigation {
    static func instant(_ input: ChartInput) throws -> Date {
        try input.validate()
        guard input.year >= 1583 else { throw CivilTimeError.unsupportedCalendar }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let wall = calendar.date(from: DateComponents(year: input.year, month: input.month,
            day: input.day, hour: input.hour, minute: input.minute)) else { throw CivilTimeError.invalidDate }
        return wall.addingTimeInterval(-input.utcOffset * 3600)
    }

    static func advance(_ input: ChartInput, step: ChartTimeStep, direction: Int,
                        history: TimeZoneHistory = .app) throws -> ChartInput {
        try input.validate()
        guard direction == 1 || direction == -1 else { throw CivilTimeError.invalidDate }
        if input.usesAutomaticTimeZone == true, step == .hour || step == .minute {
            let seconds = step == .hour ? 3600.0 : 60.0
            return try CivilTimeResolver.input(at: instant(input).addingTimeInterval(seconds * Double(direction)),
                template: input, history: history)
        }
        var result = input
        if result.year == 1582 && result.month == 10 && (5...14).contains(result.day) {
            throw CivilTimeError.invalidDate
        }
        switch step {
        case .month:
            result.month += direction
            if result.month == 13 { result.month = 1; result.year += 1 }
            if result.month == 0 { result.month = 12; result.year -= 1 }
            result.day = min(result.day, result.daysInMonth)
            if result.year == 1582 && result.month == 10 && (5...14).contains(result.day) {
                result.day = direction > 0 ? 15 : 4
            }
        case .day:
            moveDay(&result, direction: direction)
        case .minute, .hour:
            var minute = result.hour * 60 + result.minute + (step == .hour ? 60 : 1) * direction
            if minute < 0 { minute += 1440; moveDay(&result, direction: -1) }
            if minute >= 1440 { minute -= 1440; moveDay(&result, direction: 1) }
            result.hour = minute / 60; result.minute = minute % 60
        }
        try result.validate()
        if input.usesAutomaticTimeZone == true {
            guard let zone = input.timeZoneIdentifier else { throw CivilTimeError.unknownTimeZone }
            let matches = try CivilTimeResolver.matches(result, timeZoneIdentifier: zone, history: history)
            // Keep the previous offset when the target minute repeats. If
            // neither occurrence shares it, pick the first in travel direction.
            guard let chosen = matches.first(where: { abs($0.utcOffset - input.utcOffset) < 0.000001 })
                ?? (direction > 0 ? matches.first : matches.last) else { throw CivilTimeError.nonexistentTime }
            result.utcOffset = chosen.utcOffset
        }
        return result
    }

    static func chooseDay(_ day: Int, in input: ChartInput, history: TimeZoneHistory = .app) throws -> ChartInput {
        var selected = input
        selected.day = day
        try selected.validate()
        if selected.year == 1582 && selected.month == 10 && (5...14).contains(day) {
            throw CivilTimeError.invalidDate
        }
        if selected.usesAutomaticTimeZone == true {
            guard let zone = selected.timeZoneIdentifier else { throw CivilTimeError.unknownTimeZone }
            let matches = try CivilTimeResolver.matches(selected, timeZoneIdentifier: zone, history: history)
            guard let choice = matches.first(where: { abs($0.utcOffset - selected.utcOffset) < 0.000001 }) ?? matches.first else {
                throw CivilTimeError.nonexistentTime
            }
            selected.utcOffset = choice.utcOffset
        }
        return selected
    }

    private static func moveDay(_ input: inout ChartInput, direction: Int) {
        input.day += direction
        if input.year == 1582 && input.month == 10 && (5...14).contains(input.day) {
            input.day = direction > 0 ? 15 : 4
        }
        if input.day > input.daysInMonth {
            input.day = 1; input.month += 1
            if input.month == 13 { input.month = 1; input.year += 1 }
        } else if input.day < 1 {
            input.month -= 1
            if input.month == 0 { input.month = 12; input.year -= 1 }
            input.day = input.daysInMonth
        }
    }
}
