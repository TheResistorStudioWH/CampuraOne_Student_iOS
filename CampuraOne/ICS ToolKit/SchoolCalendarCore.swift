import Foundation

nonisolated struct RemoteSchoolCalendarEvent: Identifiable, Codable, Sendable {
    let uid: String
    let title: String
    let content: String?
    let startTime: Date
    let endTime: Date?
    let isAllDay: Bool
    
    var id: String { uid }
    
    init(
        uid: String,
        title: String,
        content: String? = nil,
        startTime: Date,
        endTime: Date? = nil,
        isAllDay: Bool = true
    ) {
        self.uid = uid
        self.title = title
        self.content = content
        self.startTime = startTime
        self.endTime = endTime
        self.isAllDay = isAllDay
    }
    
    func occurs(on date: Date) -> Bool {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        return overlaps(start: dayStart, end: dayEnd)
    }

    fileprivate func overlaps(start: Date, end: Date) -> Bool {
        guard startTime < end else { return false }
        // With no DTEND, the event lasts until midnight after its start date.
        if let endTime { return endTime > start }
        return startTime >= start
    }
}

nonisolated enum SchoolCalendarICSParser {
    @concurrent static func parsedEvents(_ content: String) async throws -> [RemoteSchoolCalendarEvent] {
        try Task.checkCancellation()
        let events = parse(content)
        try Task.checkCancellation()
        return events
    }

    private struct Formatters {
        let date = make("yyyyMMdd", zone: Calendar.current.timeZone)
        let utc = make("yyyyMMdd'T'HHmmss'Z'", zone: TimeZone(secondsFromGMT: 0)!)
        let floating = make("yyyyMMdd'T'HHmmss", zone: TimeZone(secondsFromGMT: 0)!)

        private static func make(_ format: String, zone: TimeZone) -> DateFormatter {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = zone
            formatter.dateFormat = format
            return formatter
        }

        func parse(_ text: String) -> Date? {
            if text.count == 8 { return date.date(from: text) }
            return (text.hasSuffix("Z") ? utc : floating).date(from: text)
        }
    }

    static func parse(_ content: String) -> [RemoteSchoolCalendarEvent] {
        let lines = unfoldedLines(content)
        let dates = Formatters()
        var events: [RemoteSchoolCalendarEvent] = []
        var currentEvent: [String: String]?
        
        for line in lines {
            if line == "BEGIN:VEVENT" {
                currentEvent = [:]
                continue
            }
            
            if line == "END:VEVENT" {
                if let currentEvent,
                   let event = makeEvent(from: currentEvent, dates: dates) {
                    events.append(event)
                }
                currentEvent = nil
                continue
            }
            
            guard currentEvent != nil else {
                continue
            }
            
            let parsedLine = parseLine(line)
            currentEvent?[parsedLine.key] = parsedLine.value
        }
        
        return events.sortedByStartTime
    }
    
    private static func unfoldedLines(_ content: String) -> [String] {
        let rawLines = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        
        var lines: [String] = []
        
        for rawLine in rawLines {
            guard !rawLine.isEmpty else { continue }
            
            if rawLine.hasPrefix(" ") || rawLine.hasPrefix("\t") {
                if let last = lines.indices.last {
                    lines[last] += String(rawLine.dropFirst())
                }
            } else {
                lines.append(rawLine)
            }
        }
        
        return lines
    }
    
    private static func parseLine(_ line: String) -> (key: String, value: String) {
        guard let colonIndex = line.firstIndex(of: ":") else {
            return (line, "")
        }
        
        let keyPart = String(line[..<colonIndex])
        let value = String(line[line.index(after: colonIndex)...])
        let key = keyPart.components(separatedBy: ";").first ?? keyPart
        
        return (key, unescaped(value))
    }
    
    private static func makeEvent(from dictionary: [String: String], dates: Formatters) -> RemoteSchoolCalendarEvent? {
        guard let startRaw = dictionary["DTSTART"],
              let startTime = dates.parse(startRaw) else {
            return nil
        }
        
        let endTime = dictionary["DTEND"].flatMap { dates.parse($0) }
        let uid = dictionary["UID"] ?? UUID().uuidString
        let title = dictionary["SUMMARY"] ?? String(localized: "校历事项")
        let content = dictionary["DESCRIPTION"]
        
        return RemoteSchoolCalendarEvent(
            uid: uid,
            title: title,
            content: content,
            startTime: startTime,
            endTime: endTime,
            isAllDay: startRaw.count == 8
        )
    }
    
    private static func unescaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }
}


nonisolated extension Array where Element == RemoteSchoolCalendarEvent {
    var sortedByStartTime: [RemoteSchoolCalendarEvent] {
        sorted { $0.startTime < $1.startTime }
    }
    
    func events(on date: Date) -> [RemoteSchoolCalendarEvent] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return filter { $0.overlaps(start: start, end: end) }.sortedByStartTime
    }

    func hasEvents(on date: Date) -> Bool {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return contains { $0.overlaps(start: start, end: end) }
    }
}
