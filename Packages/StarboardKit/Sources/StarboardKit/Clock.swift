import Foundation

/// Wall clock used by queries, demo data and freshness checks.
public protocol Clock: Sendable {
    var now: Date { get }
}

public struct SystemClock: Clock {
    public init() {}
    public var now: Date { Date() }
}

public struct FixedClock: Clock, Sendable {
    public var now: Date

    public init(now: Date) {
        self.now = now
    }
}

/// Apple Sales and Trends days follow Pacific Time.
public enum ReportingCalendar {
    public static let timeZone = TimeZone(identifier: "America/Los_Angeles")!

    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }
}

/// A civil day in the reporting calendar, independent of the viewer's time zone.
public struct CalendarDay: Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = ReportingCalendar.calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = parts.year ?? 1970
        self.month = parts.month ?? 1
        self.day = parts.day ?? 1
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public func date(calendar: Calendar = ReportingCalendar.calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date.distantPast
    }

    public func adding(days: Int, calendar: Calendar = ReportingCalendar.calendar) -> CalendarDay {
        let next = calendar.date(byAdding: .day, value: days, to: date(calendar: calendar)) ?? date(calendar: calendar)
        return CalendarDay(next, calendar: calendar)
    }
}

public struct DateRange: Hashable, Sendable, Codable {
    public var start: CalendarDay
    public var end: CalendarDay

    public init(start: CalendarDay, end: CalendarDay) {
        self.start = start
        self.end = end
    }

    public var dayCount: Int {
        var count = 0
        var cursor = start
        while cursor <= end {
            count += 1
            cursor = cursor.adding(days: 1)
            if count > 400 { break }
        }
        return count
    }

    public var days: [CalendarDay] {
        var result: [CalendarDay] = []
        var cursor = start
        while cursor <= end {
            result.append(cursor)
            cursor = cursor.adding(days: 1)
            if result.count > 400 { break }
        }
        return result
    }

    /// The preceding range of the same length, ending the day before `start`.
    public var precedingEqual: DateRange {
        let length = dayCount
        let previousEnd = start.adding(days: -1)
        let previousStart = previousEnd.adding(days: -(length - 1))
        return DateRange(start: previousStart, end: previousEnd)
    }
}

public enum MetricPeriod: String, Sendable, Codable, CaseIterable, Identifiable {
    case last7Days
    case last30Days

    public var id: String { rawValue }

    public var dayCount: Int {
        switch self {
        case .last7Days: 7
        case .last30Days: 30
        }
    }

    /// Inclusive range of `dayCount` reporting days ending on `end`.
    public func range(endingOn end: CalendarDay) -> DateRange {
        DateRange(start: end.adding(days: -(dayCount - 1)), end: end)
    }
}
