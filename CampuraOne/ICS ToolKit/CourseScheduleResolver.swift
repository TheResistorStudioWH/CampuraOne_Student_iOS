import Foundation

/// 把 ICS 中的单次、每日和每周重复课程统一展开为指定日期的实际课程。
/// 所有课表 UI 必须通过这里计算，保证对 RRULE 的理解一致。
nonisolated enum CourseScheduleResolver {
    static func events(
        on selectedDate: Date,
        from sourceEvents: [ICSEventItem],
        calendar: Calendar = .current
    ) -> [ICSEventItem] {
        Schedule(sourceEvents, calendar: calendar).events(on: selectedDate)
    }

    static func nextEvent(
        after now: Date,
        from sourceEvents: [ICSEventItem],
        searchDays: Int = 180,
        calendar: Calendar = .current
    ) -> ICSEventItem? {
        Schedule(sourceEvents, calendar: calendar).nextEvent(after: now, searchDays: searchDays)
    }

    /// Parse each rule once per timetable. Keep the calendar with the derived
    /// days so a time-zone or calendar change can invalidate the whole index.
    struct Schedule {
        let calendar: Calendar
        private let entries: [Entry]

        init(_ events: [ICSEventItem], calendar: Calendar) {
            self.calendar = calendar
            var rules: [String: Rule] = [:]
            entries = events.compactMap { event in
                guard let start = event.startDate else { return nil }
                let rule = event.recurrenceRule.map { text in
                    if let existing = rules[text] { return existing }
                    let parsed = Rule(text, calendar: calendar)
                    rules[text] = parsed
                    return parsed
                }
                return Entry(event: event, start: start, day: calendar.startOfDay(for: start), rule: rule)
            }
        }

        func events(on date: Date) -> [ICSEventItem] {
            let day = calendar.startOfDay(for: date)
            let weekday = calendar.component(.weekday, from: date)
            return entries.compactMap { $0.occurrence(on: date, day: day, weekday: weekday, calendar: calendar) }
                .sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }
        }

        func nextEvent(after now: Date, searchDays: Int = 180) -> ICSEventItem? {
            let today = calendar.startOfDay(for: now)
            let candidates = entries.filter { entry in
                if entry.start > now { return true }
                guard let rule = entry.rule else { return false }
                return rule.until.map { $0 >= today } ?? true
            }
            guard !candidates.isEmpty else { return nil }
            for offset in 0...searchDays {
                guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                let day = calendar.startOfDay(for: date)
                let weekday = calendar.component(.weekday, from: date)
                var next: ICSEventItem?
                for entry in candidates {
                    guard let event = entry.occurrence(on: date, day: day, weekday: weekday, calendar: calendar),
                          let start = event.startDate, start > now else { continue }
                    if next == nil || start < (next?.startDate ?? .distantFuture) { next = event }
                }
                if let next { return next }
            }
            return nil
        }
    }

    private struct Entry {
        let event: ICSEventItem
        let start: Date
        let day: Date
        let rule: Rule?

        func occurrence(on date: Date, day selectedDay: Date, weekday: Int, calendar: Calendar) -> ICSEventItem? {
            if day == selectedDay { return event }
            guard day < selectedDay, let rule,
                  rule.matches(originalDay: day, selectedDay: selectedDay, weekday: weekday, calendar: calendar),
                  let displayedStart = CourseScheduleResolver.date(date, usingTimeFrom: start, calendar: calendar) else {
                return nil
            }
            let duration = max(event.endDate?.timeIntervalSince(start) ?? 3600, 0)
            return ICSEventItem(
                id: "\(event.id)-\(Int(displayedStart.timeIntervalSince1970))",
                title: event.title,
                startDate: displayedStart,
                endDate: displayedStart.addingTimeInterval(duration),
                location: event.location,
                detail: event.detail,
                recurrenceRule: nil
            )
        }
    }

    private struct Rule {
        let frequency: String?
        let interval: Int
        let weekdays: [Int]?
        let until: Date?

        init(_ text: String, calendar: Calendar) {
            var values: [String: String] = [:]
            for component in text.split(separator: ";") {
                let pair = component.split(separator: "=", maxSplits: 1)
                if pair.count == 2 { values[pair[0].uppercased()] = pair[1].uppercased() }
            }
            frequency = values["FREQ"]
            interval = max(Int(values["INTERVAL"] ?? "1") ?? 1, 1)
            weekdays = values["BYDAY"]?.split(separator: ",").compactMap { weekdayNumber(for: String($0)) }
            until = values["UNTIL"].flatMap(parseUntilDate).map { calendar.startOfDay(for: $0) }
        }

        func matches(originalDay: Date, selectedDay: Date, weekday: Int, calendar: Calendar) -> Bool {
            if let until, selectedDay > until { return false }
            let component: Calendar.Component
            switch frequency {
            case "DAILY":
                component = .day
            case "WEEKLY":
                guard weekdays?.contains(weekday) ?? (calendar.component(.weekday, from: originalDay) == weekday)
                else { return false }
                component = .weekOfYear
            default:
                return false
            }
            if interval == 1 { return true }
            let distance = calendar.dateComponents([component], from: originalDay, to: selectedDay)
            return (distance.value(for: component) ?? 0) % interval == 0
        }
    }

    private static func date(_ day: Date, usingTimeFrom source: Date, calendar: Calendar) -> Date? {
        let time = calendar.dateComponents([.hour, .minute, .second], from: source)
        return calendar.date(
            bySettingHour: time.hour ?? 0,
            minute: time.minute ?? 0,
            second: time.second ?? 0,
            of: day
        )
    }

    private static func weekdayNumber(for token: String) -> Int? {
        switch String(token.suffix(2)) {
        case "SU": return 1
        case "MO": return 2
        case "TU": return 3
        case "WE": return 4
        case "TH": return 5
        case "FR": return 6
        case "SA": return 7
        default: return nil
        }
    }

    private static func parseUntilDate(_ text: String) -> Date? {
        for format in ["yyyyMMdd'T'HHmmss'Z'", "yyyyMMdd'T'HHmmss", "yyyyMMdd"] {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = text.hasSuffix("Z") ? TimeZone(secondsFromGMT: 0) : .current
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}

