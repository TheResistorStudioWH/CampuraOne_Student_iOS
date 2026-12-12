import Foundation
import Combine
import CoreLocation
import CamapKit

@MainActor
final class RoutePreviewStore: ObservableObject {
    struct OriginOption: Identifiable {
        let id: String
        let name: String
        let frameID: String
        var origin: NavigationOrigin { .node(id: id, frameID: frameID) }
    }
    @Published private(set) var target: RoutePreviewTarget?
    @Published private(set) var origin: NavigationOrigin?
    @Published private(set) var originName = String(localized: "当前位置")
    @Published var isSelectingOrigin = false
    @Published var selectedSource: NavigationSource?
    @Published private(set) var fitRequest = UUID()
    @Published private(set) var overviewRequest = UUID()
    @Published private(set) var mapBrowsingRequest = UUID()
    @Published private(set) var focusedOverlayID: String?
    @Published var panelHeight: Double = 0
    @Published private(set) var preparationError: String?
    @Published private(set) var isCalculating = false
    @Published private(set) var isSuspended = false
    @Published private(set) var actionError: String?
    @Published var scrollID: String?
    @Published private(set) var guidanceDistance = 0.0
    @Published private(set) var isPlaying = false
    @Published private(set) var waitingAtStop = false
    @Published private(set) var completedStops = 0
    @Published private(set) var guidanceLocationMessage: String?
    private var playbackTask: Task<Void, Never>?
    private var guidancePlanID: String?
    var isGuiding: Bool { navigation.isGuiding }
    var guidanceGeometry: NavigationGuidanceGeometry { navigation.guidanceGeometry }
    var guidanceSample: NavigationGuidanceGeometry.Sample? { guidanceGeometry.sample(at: guidanceDistance) }
    private var arrivalTolerance: Double {
        #if DEMO
        0.5
        #else
        10
        #endif
    }
    var hasArrived: Bool { isGuiding && nextStop == nil && guidanceDistance >= guidanceGeometry.total - arrivalTolerance }
    var distanceToNextStop: Double? { nextStopDistance.map { max(0, $0 - guidanceDistance) } }
    var nextStop: NavigationStop? {
        guard let stops = navigation.plan?.waypoints, completedStops < stops.count else { return nil }
        return stops[completedStops]
    }
    private var nextStopDistance: Double? {
        guard nextStop != nil, navigation.stopDistances.indices.contains(completedStops) else { return nil }
        return navigation.stopDistances[completedStops]
    }
    private var latestLocation: CLLocation?
    private var userID: Int?
    private var generation = UUID()
    private var resolvedDestination: String?
    private let navigation: StudentNavigationStore
    private let map: CampusMapStore
    var isPresented: Bool { target != nil }
    var isVisible: Bool { isPresented && !isSuspended }
    var canAddWaypoint: Bool {
        isPresented && origin != nil && navigation.plan?.hasRoute == true && navigation.isCurrent
            && !navigation.isWorking && !isCalculating && navigation.plan?.mapHash == map.snapshot?.hash
    }
    var requestID: UUID { generation }

    init(navigation: StudentNavigationStore, map: CampusMapStore) { self.navigation = navigation; self.map = map }

    func bind(userID: Int?) {
        guard self.userID != userID else { return }
        close(); self.userID = userID; latestLocation = nil
    }

    func updateLocation(_ location: CLLocation?) {
        latestLocation = location
        #if !DEMO
        guard isGuiding, !waitingAtStop else { return }
        guard let location, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 35,
              abs(location.timestamp.timeIntervalSinceNow) < 30,
              let frame = map.snapshot?.document.frames.first(where: { $0.id == navigation.plan?.route?.frameId }),
              CampusMapGeometry.gpsOrigin(location, frame: frame) != nil,
              let binding = frame.bindings["mapkit"] else {
            guidanceLocationMessage = String(localized: "等待准确定位…"); return
        }
        let point = binding.unproject(Point(location.coordinate.longitude, location.coordinate.latitude))
        if guidancePlanID != navigation.plan?.planID { guidanceDistance = 0; guidancePlanID = navigation.plan?.planID }
        guard let projection = guidanceGeometry.projectedProgress(of: point, after: guidanceDistance), projection.distance <= 35 else {
            guidanceLocationMessage = String(localized: "已偏离路线，请重新规划"); return
        }
        if guidanceLocationMessage != nil { guidanceLocationMessage = nil }
        advanceGuidance(to: max(guidanceDistance, projection.progress))
        #endif
    }

    func startGuidance() {
        guard navigation.isCurrent, navigation.plan?.hasRoute == true, !navigation.isWorking,
              navigation.plan?.mapHash == map.snapshot?.hash else { return }
        stopGuidance()
        navigation.beginGuidance()
        guidancePlanID = navigation.plan?.planID
        guidanceDistance = 0; completedStops = 0; waitingAtStop = false
        #if DEMO
        play()
        #else
        guidanceLocationMessage = String(localized: "等待准确定位…")
        updateLocation(latestLocation)
        #endif
        fitRoute()
    }

    func stopGuidance() {
        playbackTask?.cancel(); playbackTask = nil; isPlaying = false
        guidanceDistance = 0; completedStops = 0; waitingAtStop = false; guidanceLocationMessage = nil
        if navigation.isGuiding { navigation.returnToPreview() }
    }

    func continueFromStop() {
        guard waitingAtStop else { return }
        completedStops += 1; waitingAtStop = false
        #if DEMO
        play()
        #endif
    }

    private func advanceGuidance(to distance: Double) {
        if let stopDistance = nextStopDistance, distance >= stopDistance - arrivalTolerance {
            guidanceDistance = stopDistance; waitingAtStop = true; pausePlayback(); return
        }
        let nextDistance = min(guidanceGeometry.total, max(0, distance))
        if guidanceDistance != nextDistance { guidanceDistance = nextDistance }
        if hasArrived { pausePlayback() }
    }

    func pausePlayback() { playbackTask?.cancel(); playbackTask = nil; isPlaying = false }

    #if DEMO
    func play() {
        guard isGuiding, !hasArrived, !waitingAtStop, !isPlaying else { return }
        isPlaying = true
        playbackTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard let self, self.isGuiding, self.isPlaying else { return }
                // Accelerated local playback, independent of the phone's GPS.
                self.advanceGuidance(to: self.guidanceDistance + 1.2)
            }
        }
    }
    func nextGuidanceStep() {
        pausePlayback()
        if waitingAtStop { continueFromStop(); pausePlayback(); return }
        advanceGuidance(to: guidanceGeometry.nextVertex(after: guidanceDistance))
    }
    #endif

    private var currentGPSOrigin: NavigationOrigin? {
        #if DEMO
        return nil
        #else
        guard let location = latestLocation,
              let frame = map.snapshot?.document.frames.first(where: { $0.id == (target?.frameID ?? map.selectedFrameID) }) else { return nil }
        return CampusMapGeometry.gpsOrigin(location, frame: frame)
        #endif
    }
    var canUseCurrentLocation: Bool { currentGPSOrigin != nil }

    func useCurrentLocation() async {
        guard let gps = currentGPSOrigin else { return }
        origin = gps; originName = String(localized: "当前位置"); isSelectingOrigin = false
        await calculate()
    }

    func open(_ target: RoutePreviewTarget) {
        guard userID != nil else { return }
        close()
        self.target = target
        resolvedDestination = target.destination
    }

    func prepare() async {
        guard let userID, target != nil else { return }
        preparationError = nil
        let ticket = generation
        await map.load(userID: userID)
        // MapView may already own the initial fetch. Its store deliberately
        // returns early for duplicate loads; wait for that result here.
        while map.isLoading, ticket == generation, !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(50)) }
            catch { return }
        }
        guard ticket == generation, !Task.isCancelled else { return }
        guard map.snapshot != nil else { preparationError = map.errorMessage ?? String(localized: "学校尚未发布校园地图"); return }
        if let gps = currentGPSOrigin {
            origin = gps; originName = String(localized: "当前位置")
            await calculate()
        } else {
            #if DEMO
            if let option = originOptions.first { await selectOrigin(option) }
            else { isSelectingOrigin = true }
            #else
            isSelectingOrigin = true
            #endif
        }
    }

    var originOptions: [OriginOption] {
        guard let document = map.snapshot?.document else { return [] }
        #if DEMO
        guard let node = document.nodes.first(where: { $0.id == PreviewNavigation.startID }) else { return [] }
        return [OriginOption(id: node.id, name: String(localized: "学生宿舍17栋附近"), frameID: node.frameId)]
        #else
        let connected = Set(document.edges.filter { !$0.closed }.flatMap { [$0.from, $0.to] })
        return document.nodes.filter { connected.contains($0.id) }.map { node in
            let frame = document.frames.first { $0.id == node.frameId }
            return OriginOption(id: node.id, name: "\(node.name.isEmpty ? String(localized: "校园路点") : node.name) · \(frame?.name ?? String(localized: "校园"))", frameID: node.frameId)
        }
        #endif
    }

    func selectOrigin(_ option: OriginOption) async {
        origin = option.origin; originName = String(localized: "所选起点：\(String(describing: option.name))")
        isSelectingOrigin = false
        await calculate()
    }

    func chooseDestination(_ place: NavigationPlace) async {
        resolvedDestination = place.placeID
        await calculate()
    }

    /// Hide presentation, not the planning session. Browsing does not mutate a route.
    func suspend() {
        guard isPresented, !navigation.isWorking, !isCalculating else { return }
        stopGuidance()
        selectedSource = nil
        isSuspended = true
        panelHeight = 0
    }

    func resume() {
        guard isPresented else { return }
        isSuspended = false
        if let frameID = navigation.plan?.route?.frameId { map.selectedFrameID = frameID }
        refreshRouteFit()
    }

    func waypointIssue(for target: RoutePreviewTarget) -> String? {
        guard isPresented, navigation.plan != nil else { return String(localized: "请先设置目的地并规划一条路线，再加入途经点。") }
        guard canAddWaypoint else { return String(localized: "当前路线正在更新或已过期，请先返回路线查看。") }
        guard let id = target.destination,
              map.snapshot?.document.features.contains(where: { $0.id == id && (target.frameID == nil || $0.frameId == target.frameID) }) == true else {
            return String(localized: "这个地点尚未关联当前校园地图。")
        }
        if navigation.plan?.destination?.placeID == id { return String(localized: "这里已是当前路线的目的地。") }
        if navigation.plan?.waypoints.contains(where: { $0.placeID == id }) == true { return "这里已在当前路线的途经点中。" }
        if (navigation.plan?.waypoints.count ?? 0) >= 10 { return String(localized: "一条路线最多可添加 10 个途经点。") }
        return nil
    }

    @discardableResult
    func addWaypoint(_ target: RoutePreviewTarget, dwellMinutes: Double) async -> Bool {
        actionError = waypointIssue(for: target)
        guard actionError == nil, let id = target.destination else { return false }
        guard dwellMinutes.isFinite, (0...120).contains(dwellMinutes) else {
            actionError = String(localized: "停留时间应为 0～120 分钟。"); return false
        }
        let ticket = generation
        stopGuidance()
        isCalculating = true
        defer { if ticket == generation { isCalculating = false } }
        await navigation.addStop(placeID: id, dwellMinutes: dwellMinutes)
        guard ticket == generation else { return false }
        guard navigation.errorMessage == nil, navigation.isCurrent,
              navigation.plan?.waypoints.contains(where: { $0.placeID == id }) == true else {
            actionError = navigation.errorMessage ?? String(localized: "暂时无法加入这个途经点，请返回路线检查通行情况。")
            return false
        }
        refreshRouteFit()
        return true
    }

    /// Keep the actual origin and accepted stops; explicit destinations clear a course deadline.
    @discardableResult
    func setDestination(_ newTarget: RoutePreviewTarget) async -> Bool {
        actionError = nil
        guard let id = newTarget.destination,
              map.snapshot?.document.features.contains(where: { $0.id == id && (newTarget.frameID == nil || $0.frameId == newTarget.frameID) }) == true else {
            actionError = String(localized: "这个地点尚未关联当前校园地图。"); return false
        }
        guard isPresented else { open(newTarget); return true }
        guard canAddWaypoint else {
            actionError = String(localized: "当前路线正在更新或已过期，请先返回路线查看。"); return false
        }
        if navigation.plan?.destination?.placeID == id { return true }
        guard navigation.plan?.waypoints.contains(where: { $0.placeID == id }) != true else {
            actionError = String(localized: "这里已是途经点，请先在路线中移除，再设为目的地。"); return false
        }
        let ticket = generation
        stopGuidance()
        isCalculating = true
        defer { if ticket == generation { isCalculating = false } }
        await navigation.update(destination: id, clearArrival: true)
        guard ticket == generation else { return false }
        guard navigation.errorMessage == nil, navigation.isCurrent, navigation.plan?.destination?.placeID == id else {
            actionError = navigation.errorMessage ?? String(localized: "目的地尚未更新，请返回路线检查。"); return false
        }
        target = newTarget
        resolvedDestination = id
        refreshRouteFit()
        return true
    }

    func calculate() async {
        guard let origin, target != nil, !navigation.isWorking, !isCalculating else { return }
        stopGuidance()
        let ticket = generation
        focusedOverlayID = nil
        isCalculating = true
        defer { if ticket == generation { isCalculating = false } }
        preparationError = nil
        if navigation.plan == nil || navigation.requiresRestart {
            navigation.discardPreview()
            await navigation.startPreview(origin: origin, destination: resolvedDestination)
        } else if navigation.requiresReplan {
            await navigation.replan(origin: origin, destination: resolvedDestination)
        } else {
            await navigation.update(origin: origin, destination: resolvedDestination)
        }
        guard ticket == generation else { return }
        if navigation.plan?.resolutionReason == "choose_start_on_published_network"
            || navigation.plan?.resolutionReason?.contains("origin") == true { isSelectingOrigin = true }
        if let frame = navigation.plan?.route?.frameId { map.selectedFrameID = frame }
        fitRequest = UUID()
    }

    func showOverview() {
        mapBrowsingRequest = UUID()
        fitRoute()
    }

    func focusOverlay(_ id: String) {
        guard navigation.isCurrent, let overlay = navigation.plan?.overlays.first(where: { $0.id == id }),
              map.snapshot?.document.frames.contains(where: { $0.id == overlay.frameId }) == true else { return }
        map.selectedFrameID = overlay.frameId
        focusedOverlayID = id
        mapBrowsingRequest = UUID()
        overviewRequest = UUID()
        fitRequest = UUID()
    }

    func refreshRouteFit() {
        if let id = focusedOverlayID, navigation.plan?.overlays.contains(where: { $0.id == id }) != true { focusedOverlayID = nil }
        fitRequest = UUID()
    }
    func fitRoute() {
        focusedOverlayID = nil
        if let frameID = navigation.plan?.route?.frameId, map.snapshot?.document.frames.contains(where: { $0.id == frameID }) == true {
            map.selectedFrameID = frameID
        }
        overviewRequest = UUID(); fitRequest = UUID()
    }

    func close() {
        stopGuidance()
        generation = UUID()
        target = nil; origin = nil; resolvedDestination = nil; focusedOverlayID = nil
        isSuspended = false; actionError = nil; scrollID = nil
        isSelectingOrigin = false; selectedSource = nil; panelHeight = 0; preparationError = nil; isCalculating = false
        navigation.discardPreview()
    }
}
