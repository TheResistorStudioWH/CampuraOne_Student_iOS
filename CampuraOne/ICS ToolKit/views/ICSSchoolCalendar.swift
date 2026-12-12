//
//  ICSSchoolCalendar.swift
//  CampuraOne
//
//  Created by Lin Shay on 11/06/2026.
//

import SwiftUI
import PetaKitUIX
import SwiftData

#Preview("app - 已登录") {
    PreviewAppView()
}

struct ICSSchoolCalendar: View {
    @StateObject private var viewModel = LoadableListViewModel<RemoteSchoolCalendarEvent>(loader: {
        try await RemoteSchoolCalendarService.shared.fetchSchoolCalendar()
    })
    
    @StateObject private var schoolNameViewModel = LoadableListViewModel<String>(loader: {
        try await RemoteSchoolCalendarService.shared.fetchSchoolName()
    })
    
    private let calendar = Calendar.current
    
    private var events: [RemoteSchoolCalendarEvent] {
        viewModel.items
    }
    
    private var schoolName: String {
        schoolNameViewModel.items.first ?? String(localized: "你的学校")
    }
    
    private var groupedEvents: [(month: Date, events: [RemoteSchoolCalendarEvent])] {
        let grouped = Dictionary(grouping: events.sortedByStartTime) { event in
            calendar.startOfMonth(for: event.startTime)
        }
        
        return grouped
            .map { ($0.key, $0.value.sortedByStartTime) }
            .sorted { $0.month < $1.month }
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                
                if viewModel.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                } else if let errorMessage = viewModel.errorMessage {
                    errorView(errorMessage)
                } else if events.isEmpty {
                    emptyView
                } else {
                    fullCalendarContent
                }
            }
            .padding()
        }
        .task {
            async let loadCalendar: Void = viewModel.load()
            async let loadSchoolName: Void = schoolNameViewModel.load()
            _ = await (loadCalendar, loadSchoolName)
        }
    }
    
    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(schoolName)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
            
            Text("查看本学期重要安排")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
    
    private var fullCalendarContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            todayCard
            
            ForEach(groupedEvents, id: \.month) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(monthTitle(group.month))
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                    
                    VStack(spacing: 10) {
                        ForEach(group.events) { event in
                            FullCalendarEventRow(event: event)
                        }
                    }
                }
            }
        }
    }
    
    private var todayCard: some View {
        let todayEvents = events.events(on: Date())
        
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "sun.max.fill")
                    .foregroundStyle(.tint)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text("Today")
                        .font(.headline)
                    Text(dayTitle(Date()))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
            }
            
            if todayEvents.isEmpty {
                Text("今天暂无校历事项")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(todayEvents.prefix(3)) { event in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(.tint)
                            .frame(width: 6, height: 6)
                        Text(event.title)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.tint.opacity(0.12))
        }
    }
    
    private var emptyView: some View {
        ContentUnavailableView(
            "暂无校历",
            systemImage: "calendar",
            description: Text("服务器暂时没有返回校历数据")
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
    
    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(.orange)
            Text("校历加载失败：\(String(describing: message))")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
    
    private func monthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        return formatter.string(from: date)
    }
    
    private func dayTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("MMMEd")
        return formatter.string(from: date)
    }
}

struct ICSSchoolCalendarMini: View {
    var onOpen: () -> Void = {}

    @StateObject private var viewModel = LoadableListViewModel<RemoteSchoolCalendarEvent>(loader: {
        try await RemoteSchoolCalendarService.shared.fetchSchoolCalendar()
    })

    @State private var selectedDate: Date = Calendar.current.startOfDay(for: Date())
    
    private let calendar = Calendar.current
    
    private var events: [RemoteSchoolCalendarEvent] {
        viewModel.items
    }
    
    private var selectedDateEvents: [RemoteSchoolCalendarEvent] {
        events.events(on: selectedDate)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if viewModel.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onOpen)
            } else if viewModel.errorMessage != nil {
                miniErrorView
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onOpen)
            } else {
                let selectedEvents = selectedDateEvents
                selectedDateHeader(count: selectedEvents.count)
                    .beButton(onOpen)
                    .buttonStyle(.plain)

                SchoolCalendarDateWheel(selection: $selectedDate, calendar: calendar) { day in
                    events.hasEvents(on: day)
                }

                weekEventList(selectedDateEvents: selectedEvents)
                    .beButton(onOpen)
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .accessibilityHint("打开完整校历")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            await viewModel.load()
        }
    }
    
    private func selectedDateHeader(count: Int) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(selectedDateTitle)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.numericText())

            Spacer(minLength: 4)

            Text("\(count) 项")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background {
                    Capsule(style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                }
                .contentTransition(.numericText())
        }
    }

    private func weekEventList(selectedDateEvents: [RemoteSchoolCalendarEvent]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if selectedDateEvents.isEmpty {
                Label(emptySelectedDateTitle, systemImage: "checkmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ForEach(selectedDateEvents.prefix(2)) { event in
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(Color.accentColor)
                            .frame(width: 3, height: 20)
                        
                        VStack(alignment: .leading, spacing: 1) {
                            Text(event.title)
                                .font(.caption)
                                .fontWeight(.semibold)
                                .lineLimit(1)
                            
                            Text(miniDateTitle(event))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                
                if selectedDateEvents.count > 2 {
                    Text("还有 \(selectedDateEvents.count - 2) 项")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, 2)
        .animation(.snappy(duration: 0.24), value: selectedDate)
    }
    
    private var miniErrorView: some View {
        VStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("校历加载失败")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var selectedDateTitle: String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        let dateTitle = formatter.string(from: selectedDate)

        if calendar.isDateInToday(selectedDate) {
            return String(localized: "\(String(describing: dateTitle)) · 今天")
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        if calendar.isDate(selectedDate, inSameDayAs: tomorrow) {
            return String(localized: "\(String(describing: dateTitle)) · 明天")
        }
        return dateTitle
    }

    private var emptySelectedDateTitle: String {
        if calendar.isDateInToday(selectedDate) {
            return String(localized: "今天暂无校历事项")
        }
        
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        if calendar.isDate(selectedDate, inSameDayAs: tomorrow) {
            return String(localized: "明天暂无校历事项")
        }
        
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return String(localized: "\(formatter.string(from: selectedDate))暂无事项")
    }

    private func miniDateTitle(_ event: RemoteSchoolCalendarEvent) -> String {
        if event.occurs(on: selectedDate), calendar.isDateInToday(selectedDate) {
            return String(localized: "今天")
        }
        
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        if event.occurs(on: selectedDate), calendar.isDate(selectedDate, inSameDayAs: tomorrow) {
            return String(localized: "明天")
        }
        
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: event.startTime)
    }
}

private struct FullCalendarEventRow: View {
    let event: RemoteSchoolCalendarEvent
    private let calendar = Calendar.current
    
    private var isToday: Bool {
        event.occurs(on: Date())
    }
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 2) {
                Text(dayNumber(event.startTime))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(isToday ? .white : .primary)
                Text(monthShort(event.startTime))
                    .font(.caption2)
                    .foregroundStyle(isToday ? .white.opacity(0.85) : .secondary)
            }
            .frame(width: 52, height: 52)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isToday ? Color.accentColor : Color.secondary.opacity(0.12))
            }
            
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(event.title)
                        .font(.headline)
                        .lineLimit(2)
                    
                    if isToday {
                        Text("TODAY")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.tint, in: Capsule())
                    }
                }
                
                Text(dateRangeTitle(event))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                
                if let content = event.content, !content.isEmpty {
                    Text(content)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            
            Spacer(minLength: 0)
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(isToday ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.08))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(isToday ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
        }
    }
    
    private func dayNumber(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "d"
        return formatter.string(from: date)
    }
    
    private func monthShort(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("MMM")
        return formatter.string(from: date)
    }
    
    private func dateRangeTitle(_ event: RemoteSchoolCalendarEvent) -> String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("yMMMd")
        
        if event.isAllDay,
           let endTime = event.endTime,
           !calendar.isDate(event.startTime, inSameDayAs: endTime) {
            let displayEnd = calendar.date(byAdding: .day, value: -1, to: endTime) ?? endTime
            if calendar.isDate(event.startTime, inSameDayAs: displayEnd) {
                return formatter.string(from: event.startTime)
            }
            return "\(formatter.string(from: event.startTime)) - \(formatter.string(from: displayEnd))"
        }
        
        guard let endTime = event.endTime else {
            return formatter.string(from: event.startTime)
        }
        
        if calendar.isDate(event.startTime, inSameDayAs: endTime) {
            return formatter.string(from: event.startTime)
        }
        
        return "\(formatter.string(from: event.startTime)) - \(formatter.string(from: endTime))"
    }
}

private final class RemoteSchoolCalendarService {
    static let shared = RemoteSchoolCalendarService()
    
    private init() {}
    
    /// The authenticated profile supplies the instance school. No hard-coded ID
    /// may select another school on a self-hosted deployment.
    func fetchSchoolName() async throws -> [String] {
        let schoolID = try await RemoteDataService.shared.fetchMyStudentProfile().schoolID
        let school = try await RemoteDataService.shared.fetchSchool(schoolID: schoolID)
        return [school.schoolName]
    }
    
    func fetchSchoolCalendar() async throws -> [RemoteSchoolCalendarEvent] {
        let student = try await RemoteDataService.shared.fetchMyStudentProfile()
        let content = try await RemoteDataService.shared.fetchSchoolCalendarICS(schoolID: student.schoolID)
        return try await SchoolCalendarICSParser.parsedEvents(content)
    }
}

private extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        let components = dateComponents([.year, .month], from: date)
        return self.date(from: components) ?? startOfDay(for: date)
    }
}
