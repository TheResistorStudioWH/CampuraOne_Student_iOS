import Foundation
import CamapKit

/// Offline CPU workloads. Check the results, not elapsed time, on different machines.
@main struct PerformanceChecks {
    @inline(never) static func measure(_ name: String, expected: Int, _ body: () -> Int) {
        precondition(body() == expected, name)
        var times: [Double] = []
        for _ in 0..<5 {
            let start = DispatchTime.now().uptimeNanoseconds
            let checksum = body()
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            precondition(checksum == expected, name)
            times.append(Double(elapsed) / 1_000_000)
        }
        print(name, String(format: "%.3f ms (median of 5)", times.sorted()[2]))
    }

    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        NSTimeZone.default = calendar.timeZone
        let dates = ["2026-10-23 12:00:00", "2026-10-21T04:00:00.125Z", "2026-10-21T04:00:00Z",
                     "2026-10-22", "2026/10/22", "2026-10-21T12:00:00"]
        measure("Parse 600 API dates", expected: 1_075_559_040_000) {
            (0..<600).reduce(0) { $0 + Int(APIDate.parse(dates[$1 % dates.count])!.timeIntervalSince1970) }
        }

        let start = APIDate.parse("2026-10-19 08:00:00")!
        func day(_ index: Int) -> Date { start.addingTimeInterval(86_400 * Double(index)) }
        let courses = (0..<24).map { i in
            ICSEventItem(id: String(i), title: "Course", startDate: start.addingTimeInterval(Double(i) * 600),
                         recurrenceRule: "FREQ=WEEKLY;BYDAY=MO,TH;UNTIL=20261226T060000Z")
        }
        let prepared = CourseScheduleResolver.Schedule(courses, calendar: calendar)
        precondition(prepared.events(on: day(-1)).isEmpty)
        precondition(prepared.events(on: day(0)) == courses)
        precondition(prepared.events(on: day(3)).first?.id == "0-\(Int(day(3).timeIntervalSince1970))")
        precondition(prepared.nextEvent(after: start)?.id == "1", "Skip the course starting now")
        precondition(prepared.nextEvent(after: day(1), searchDays: 1) == nil)
        precondition(prepared.nextEvent(after: day(1), searchDays: 2)?.startDate == day(3))
        let recurring = ICSEventItem(id: "daily", title: "Daily", startDate: start,
                                     recurrenceRule: "FREQ=DAILY;INTERVAL=2;UNTIL=20261023")
        let daily = CourseScheduleResolver.Schedule([recurring], calendar: calendar)
        precondition(daily.events(on: day(1)).isEmpty && daily.events(on: day(4)).count == 1)
        precondition(daily.events(on: day(6)).isEmpty, "UNTIL is inclusive only through the last day")
        measure("Next course after expiry, 180-day window", expected: 0) {
            CourseScheduleResolver.nextEvent(after: day(90), from: courses, calendar: calendar) == nil ? 0 : 1
        }
        measure("Resolve 70 days independently", expected: 456) {
            (1...70).reduce(0) { $0 + CourseScheduleResolver.events(on: day($1), from: courses, calendar: calendar).count }
        }
        let events = (0..<200).map { i in
            RemoteSchoolCalendarEvent(uid: String(i), title: "Test", startTime: day(i), endTime: day(i + 2))
        }
        let single = [RemoteSchoolCalendarEvent(uid: "one", title: "Test", startTime: start)]
        precondition(single.hasEvents(on: start) && !single.hasEvents(on: day(1)))
        precondition(events.hasEvents(on: day(201)) && !events.hasEvents(on: day(202)))
        measure("Calendar, 200 events over 90 days", expected: 267) {
            (0..<90).reduce(0) { $0 + events.events(on: day($1)).count }
        }

        let items = (0..<106).map { i in
            CampusMarkerLayout.Item(id: String(i), point: CGPoint(x: (i * 113) % 390, y: (i * 53) % 800))
        }
        measure("Cluster 106 markers 100 times", expected: 1_638_000) {
            var result = 0
            for i in 0..<100 {
                let clusters = CampusMarkerLayout.clusters(items, separation: CGFloat(64 + i % 2))
                for c in clusters { result += c.id.count + Int(c.center.x + c.center.y) }
            }
            return result
        }

        let points = (0..<500).map { Point(Double($0), Double($0 % 5)) }
        let geometry = NavigationGuidanceGeometry(points: points)
        measure("Project 100 locations onto 500 points", expected: 9_577_110) {
            var result = 0
            for i in 0..<100 {
                let sample = geometry.projectedProgress(of: Point(Double(i), 2), after: 0)!
                result += Int(sample.progress * 1000)
            }
            return result
        }
    }
}
