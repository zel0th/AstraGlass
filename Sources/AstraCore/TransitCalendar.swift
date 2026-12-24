import Foundation

/// Local, opt-in calendar file. Every entry is the approximate interpolation
/// from the engine's monthly search, not a refined nearest-minute crossing.
/// UTC DATE-TIME values avoid ambiguities at a historical DST fold.
enum TransitCalendar {
    struct Entry {
        let uid: String
        let date: Date
        let summary: String
        let description: String
    }

    static func render(_ entries: [Entry], generatedAt: Date = Date()) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//AstraGlass//Transit calendar//EN",
                     "CALSCALE:GREGORIAN"]
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            lines += ["BEGIN:VEVENT", "UID:" + escape(entry.uid),
                      "DTSTAMP:" + formatter.string(from: generatedAt),
                      "DTSTART:" + formatter.string(from: entry.date),
                      "SUMMARY:" + escape(entry.summary), "DESCRIPTION:" + escape(entry.description),
                      "TRANSP:TRANSPARENT", "CLASS:PRIVATE", "END:VEVENT"]
        }
        lines.append("END:VCALENDAR")
        return Data((lines.flatMap(fold).joined(separator: "\r\n") + "\r\n").utf8)
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
    }

    /// RFC 5545 folds at 75 octets, including initial continuation whitespace.
    /// Iterate Unicode scalars rather than bytes so UTF-8 is never split.
    private static func fold(_ value: String) -> [String] {
        var lines: [String] = []
        var line = ""
        var bytes = 0
        for scalar in value.unicodeScalars {
            let count = String(scalar).utf8.count
            if bytes + count > 75 {
                lines.append(line)
                line = " "
                bytes = 1
            }
            line.unicodeScalars.append(scalar)
            bytes += count
        }
        lines.append(line)
        return lines
    }
}
