import SwiftUI
import PetaKitUIX

/// A compact "before leaving" summary remains visible when the sheet is collapsed.
struct RouteTravelSummary: View {
    let plan: NavigationPlan
    var body: some View {
        if let timing = plan.timing, let path = plan.route {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) {
                    duration(timing)
                    Spacer(minLength: 0)
                    distanceAndArrival(timing, path)
                }
                VStack(alignment: .leading, spacing: 8) {
                    duration(timing)
                    distanceAndArrival(timing, path)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("route.travelSummary")
        }
    }

    private func duration(_ timing: NavigationTiming) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(max(1, Int(ceil(Double(timing.totalSeconds) / 60))))")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit().contentTransition(.numericText())
            Text("分钟").font(.headline)
        }.foregroundStyle(Color.accentColor).fixedSize()
    }

    private func distanceAndArrival(_ timing: NavigationTiming, _ path: NavigationRoute) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(path.distanceMeters.formatted(.number.precision(.fractionLength(0))) + String(localized: " 米"), systemImage: "figure.walk")
                .font(.subheadline.weight(.semibold))
            Text("预计 \(String(describing: timing.estimatedArrival.formatted(date: .omitted, time: .shortened))) 到达")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The path reads like a short itinerary rather than a wall of independent labels.
struct RouteJourneyCard: View {
    let plan: NavigationPlan
    let originName: String
    let changeOrigin: () -> Void
    @ObservedObject private var navigation = StudentNavigationStore.shared
    @ObservedObject private var route = RoutePreviewStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            endpoint(title: originName, caption: String(localized: "起点"), symbol: "circle.fill", tint: .accentColor) {
                MapPanelIconButton(title: String(localized: "修改起点"), symbol: "pencil", tint: .accentColor, action: changeOrigin)
            }
            ForEachWithIndex(plan.waypoints, id: \.id) { index, stop in
                Group {
                    connector
                    endpoint(title: stop.name,
                             caption: "途经 \(index + 1) · \(stop.dwellSeconds == 0 ? String(localized: "不停留") : "停留约 \(Int(ceil(Double(stop.dwellSeconds) / 60))) 分钟")",
                             symbol: "\(index + 1).circle.fill", tint: .green) {
                        if !navigation.isGuiding { stopMenu(stop) }
                    }
                }
            }
            connector
            endpoint(title: plan.destination?.name ?? String(localized: "目的地"), caption: String(localized: "终点"), symbol: "mappin.circle.fill", tint: .orange) { EmptyView() }
            if !navigation.isGuiding {
                Divider().padding(.vertical, 14)
                Label("从仪表盘添加途经点", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .beButton {
                        ContentBrowserStore.shared.close()
                        route.suspend()
                    }.buttonStyle(.plain)
                    .disabled(!route.canAddWaypoint)
                    .accessibilityIdentifier("route.browseStops")
            }
        }
        .mapPanelCard()
        .accessibilityIdentifier("route.itinerary")
    }

    private var connector: some View {
        Rectangle().fill(Color.secondary.opacity(0.25))
            .frame(width: 1, height: 14).padding(.leading, 9)
            .accessibilityHidden(true)
    }

    private func endpoint<Accessory: View>(title: String, caption: String, symbol: String, tint: Color,
                                          @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(tint).frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(caption).font(.caption).foregroundStyle(.secondary)
                Text(title).font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            accessory()
        }
    }

    private func stopMenu(_ stop: NavigationStop) -> some View {
        Menu {
            Menu(String(localized: "更改停留时间"), systemImage: "clock") {
                ForEach([0, 2, 5, 10, 15, 30], id: \.self) { minutes in
                    Label(minutes == 0 ? String(localized: "不停留") : String(localized: "\(String(describing: minutes)) 分钟"),
                          systemImage: stop.dwellSeconds == minutes * 60 ? "checkmark" : "clock")
                        .beButton { Task { await navigation.update(durations: [stop.id: Double(minutes)]) } }
                }
            }
            Label("移除途经点", systemImage: "minus.circle").beButton(role: .destructive) {
                Task { await navigation.removeStop(stop.id) }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Color.primary.opacity(0.055), in: Circle())
        }
        .disabled(!navigation.isCurrent || navigation.isWorking || route.isCalculating)
        .accessibilityLabel("管理途经点：\(String(describing: stop.name))")
        .accessibilityIdentifier("route.stop.\(stop.id)")
    }
}

struct RouteScheduleAllowance: View {
    let plan: NavigationPlan

    var body: some View {
        if let timing = plan.timing, timing.remainingSeconds != nil || plan.schedule != nil {
            VStack(alignment: .leading, spacing: 12) {
                if let remaining = timing.remainingSeconds {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: remaining >= 0 ? "clock.badge.checkmark" : "clock.badge.exclamationmark")
                            .font(.title3).foregroundStyle(remaining >= 0 ? Color.green : Color.orange)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(remaining >= 0 ? String(localized: "仍有 \(String(describing: margin(remaining)))余量") : String(localized: "可能晚到约 \(String(describing: max(1, Int(ceil(Double(-remaining) / 60))))) 分钟"))
                                .font(.headline).foregroundStyle(.primary)
                            Text("按保守到达时间及提前量估算").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if let schedule = plan.schedule {
                    if timing.remainingSeconds != nil { Divider() }
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "book.closed").foregroundStyle(.secondary).frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(schedule.title).font(.subheadline.weight(.semibold))
                            Text(schedule.location).font(.subheadline).foregroundStyle(.secondary)
                            Text("\(String(describing: Date(timeIntervalSince1970: schedule.startAt).formatted(date: .omitted, time: .shortened))) 开始上课")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .mapPanelCard()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("route.timeAllowance")
        }
    }

    private func margin(_ seconds: Int) -> String {
        seconds < 60 ? String(localized: "\(String(describing: seconds)) 秒") : String(localized: "\(String(describing: seconds / 60)) 分钟")
    }
}
