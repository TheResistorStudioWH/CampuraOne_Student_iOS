import SwiftUI
import PetaKitUIX

/// One set of commerce-to-route actions, including quick actions from dashboard cards.
struct ContentRouteActions: View {
    @ObservedObject var page: ContentPreviewPage
    @ObservedObject var browser: ContentBrowserStore
    let detail: ContentPreviewDetail
    @ObservedObject private var map = CampusMapStore.shared
    @ObservedObject private var route = RoutePreviewStore.shared
    @ObservedObject private var navigation = StudentNavigationStore.shared
    @State private var isPerforming = false
    @State private var message: String?
    @State private var waypointTarget: RoutePreviewTarget?
    @State private var showsWaypointOptions = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var merchant: ContentMerchant? {
        if detail.merchants.count == 1 { return detail.merchants.first }
        return detail.merchants.first { $0.id == page.routeMerchantID }
    }
    private var target: RoutePreviewTarget? { merchant.flatMap { browser.repository.boundPlace(for: $0) } }
    private var quickRequest: String { "\(page.routeIntent?.rawValue ?? "")-\(page.routeMerchantID ?? "")" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if detail.merchants.count > 1 {
                Menu {
                    ForEach(detail.merchants) { shop in
                        Label(shop.name, systemImage: page.routeMerchantID == shop.id ? "checkmark" : "storefront")
                            .beButton { page.routeMerchantID = shop.id }
                    }
                } label: {
                    HStack {
                        Label(merchant?.name ?? String(localized: "先选择适用商家"), systemImage: "storefront")
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.up.chevron.down")
                    }
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .accessibilityIdentifier("content.route.merchant")
            }
            if let target {
                Group {
                    if typeSize.isAccessibilitySize { VStack(spacing: 10) { routeButtons(target) } }
                    else { HStack(spacing: 10) { routeButtons(target) } }
                }
                .disabled(isPerforming || map.isLoading || navigation.isWorking)
                if route.isSuspended, let destination = navigation.plan?.destination {
                    Text("当前行程前往\(String(describing: destination.name))，加入途经点后会重新计算用时。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Label(locationMessage, systemImage: map.isLoading ? "location.magnifyingglass" : "mappin.slash")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            if isPerforming { ProgressView("正在更新路线…").font(.caption) }
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("content.route.message")
                if route.isSuspended {
                    Label("返回当前路线", systemImage: "arrow.turn.up.left")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                        .beButton(route.resume).buttonStyle(.plain)
                }
            }
        }
        .task(id: quickRequest) {
            guard let intent = page.routeIntent else { return }
            await map.loadIfNeeded()
            while map.isLoading, !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
            guard !Task.isCancelled, browser.current === page else { return }
            if detail.merchants.count > 1, merchant == nil { return }
            page.routeIntent = nil
            guard let target else { message = locationMessage; return }
            request(intent, target: target)
        }
        .confirmationDialog("预计在这里停留多久？", isPresented: $showsWaypointOptions, titleVisibility: .visible) {
            ForEach([0, 2, 5, 10, 15, 30], id: \.self) { minutes in
                Text(minutes == 0 ? String(localized: "只途经，不停留") : String(localized: "停留 \(String(describing: minutes)) 分钟")).beButton {
                    if let target = waypointTarget {
                        waypointTarget = nil
                        perform(.waypoint, target: target, minutes: Double(minutes))
                    }
                }
            }
            Text("取消").beButton(role: .cancel) { waypointTarget = nil }
        } message: {
            Text("停留会计入总用时和上课余量；路线目的地保持不变。")
        }
    }

    @ViewBuilder private func routeButtons(_ target: RoutePreviewTarget) -> some View {
        MapPanelAction(title: String(localized: "设为目的地"), symbol: ContentRouteIntent.destination.symbol, prominent: true) {
            request(.destination, target: target)
        }.accessibilityIdentifier("content.preview.route")
        MapPanelAction(title: String(localized: "加入途经点"), symbol: "plus.circle") { request(.waypoint, target: target) }
            .accessibilityIdentifier("content.route.waypoint")
        MapPanelIconButton(title: String(localized: "在地图上查看商家"), symbol: "scope", tint: .accentColor) {
            if let id = target.destination { map.focus(on: [id]) }
        }.accessibilityIdentifier("content.preview.map")
    }

    private var locationMessage: String {
        if detail.merchants.isEmpty { return String(localized: "暂未关联商家") }
        if detail.merchants.count > 1, merchant == nil { return String(localized: "请选择这次要前往的具体商家。") }
        if map.isLoading { return String(localized: "正在读取商家位置…") }
        if map.merchantError != nil || map.errorMessage != nil { return String(localized: "商家位置暂不可用，请刷新地图后再试。") }
        return String(localized: "商家暂未设置位置")
    }

    private func request(_ intent: ContentRouteIntent, target: RoutePreviewTarget) {
        guard !isPerforming, browser.current === page else { return }
        message = nil
        if intent == .waypoint {
            if let issue = route.waypointIssue(for: target) { message = issue }
            else { waypointTarget = target; showsWaypointOptions = true }
        } else { perform(intent, target: target) }
    }

    private func perform(_ intent: ContentRouteIntent, target: RoutePreviewTarget, minutes: Double = 0) {
        guard !isPerforming, browser.current === page else { return }
        isPerforming = true
        Task { @MainActor in
            let success = intent == .waypoint
                ? await route.addWaypoint(target, dwellMinutes: minutes)
                : await route.setDestination(target)
            guard browser.current === page else { return }
            isPerforming = false
            if success { route.resume() }
            else { message = route.actionError }
        }
    }
}

/// A long press supplements normal tapping without taking over the ad swipe gesture.
struct ContentRouteContextMenu: ViewModifier {
    let reference: CampusContentReference?
    var advertisement: Advertisement?

    func body(content: Content) -> some View {
        content.contextMenu {
            if reference != nil {
                Label("查看详情", systemImage: "info.circle").beButton { open() }
                Divider()
                ForEach([ContentRouteIntent.destination, .waypoint], id: \.rawValue) { intent in
                    Label(intent.title, systemImage: intent.symbol).beButton { open(intent) }
                }
            }
        }
    }

    private func open(_ intent: ContentRouteIntent? = nil) {
        guard let reference else { return }
        ContentBrowserStore.shared.open(reference, advertisement: advertisement, routeIntent: intent)
    }
}
