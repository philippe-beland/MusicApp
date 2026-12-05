import Foundation

/// Postgres `DATE` columns travel as "yyyy-MM-dd" strings (Python parses them as datetimes).
enum DBDate {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    static func parse(_ string: String?) -> Date? {
        // Tolerate timestamps ("2024-01-31T00:00:00") by keeping the date part.
        string.flatMap { formatter.date(from: String($0.prefix(10))) }
    }

    static func string(_ date: Date?) -> String? {
        date.map { formatter.string(from: $0) }
    }
}
