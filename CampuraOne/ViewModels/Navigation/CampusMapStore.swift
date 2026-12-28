import Foundation
import Combine
import CamapKit

@MainActor
final class CampusMapStore: ObservableObject {
    struct Client {
        var school: () async throws -> Int
        var fetch: (Int, String?) async throws -> CampusMapResponse
        var merchants: ((Int) async throws -> CampusMerchantBindings)? = nil
        var publicMap: PublicCampusMapSync? = nil
    }

    struct FocusRequest: Identifiable {
        let id = UUID()
        let featureIDs: [String]
    }

    @Published private(set) var focusRequest: FocusRequest?
    @Published private(set) var snapshot: CampusMapSnapshot?
    @Published private(set) var merchants: [CampusMerchantBindings.Entry] = [] {
        didSet { merchantMarkers = makeMerchantMarkers() }
    }
    private(set) var merchantMarkers: [MerchantMarker] = []
    private(set) var drawing: CampusDrawingData?
    @Published private(set) var merchantError: String?
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var revision = UUID()
    @Published private(set) var publicationState: PublicCampusMapManifest.State?
    @Published private(set) var lastMapCheck: Date?
    @Published private(set) var retryWhenOnline = false
    private var mapTask: Task<CampusMapSnapshot?, Error>?
    private var needsMapCheck = false
    private var damagedCache = false
    @Published var displayMode: CampusMapDisplayMode = .blended
    @Published var selectedFrameID: String? {
        didSet { rebuildDrawing() }
    }
    @Published private(set) var placements: [String: TemporaryCampusPlacement] = [:]
    private var userID: Int?
    private var generation = UUID()
    private let client: Client

    init(client: Client) {
        self.client = client
    }

    func bind(userID: Int?) {
        guard self.userID != userID else { return }
        self.userID = userID
        generation = UUID()
        mapTask?.cancel()
        mapTask = nil
        needsMapCheck = false
        damagedCache = false
        publicationState = nil
        lastMapCheck = nil
        retryWhenOnline = false
        snapshot = nil
        focusRequest = nil
        merchants = []
        merchantError = nil
        selectedFrameID = nil
        displayMode = .blended
        placements = [:]
        errorMessage = nil
        isLoading = false
        revision = UUID()
    }

    struct MerchantMarker: Identifiable {
        let id: String
        let title: String
        let frameID: String
        let point: Point
        let reference: CampusContentReference
        let count: Int
    }

    /// Indoor shops share their building's entry marker, so several floors do
    /// not become an overlapping wall of names on the outdoor campus map.
    private func makeMerchantMarkers() -> [MerchantMarker] {
        guard !merchants.isEmpty, let document = snapshot?.document else { return [] }
        let features = Dictionary(uniqueKeysWithValues: document.features.map { ($0.id, $0) })
        let groups = Dictionary(grouping: merchants) { $0.mapLocation.buildingId ?? $0.placeID }
        return groups.keys.sorted().compactMap { id in
            guard let entries = groups[id], let first = entries.first,
                  let feature = features[id] ?? features[first.placeID],
                  let reference = first.reference else { return nil }
            let isGroup = entries.count > 1
            let title = isGroup ? (feature.name == "建筑" ? String(localized: "\(String(describing: entries.count))家商户") : feature.name)
                : (features[first.placeID]?.name ?? feature.name)
            return MerchantMarker(id: id, title: title, frameID: feature.frameId,
                point: CampusMapGeometry.center(of: feature.geometry.points),
                reference: isGroup ? .place(feature.id) : reference, count: entries.count)
        }
    }

    func clearFocus() { focusRequest = nil }

    func focus(on featureIDs: [String]) {
        guard let document = snapshot?.document else { return }
        let valid = featureIDs.filter { id in document.features.contains { $0.id == id } }
        guard let first = valid.first, let feature = document.features.first(where: { $0.id == first }) else { return }
        selectedFrameID = feature.frameId
        focusRequest = FocusRequest(featureIDs: valid)
    }

    func reload() async {
        guard let userID else { return }
        await load(userID: userID, force: true)
    }

    func merchant(at placeID: String) -> CampusMerchantBindings.Entry? {
        merchants.first { $0.placeID == placeID }
    }

    func routeTarget(for reference: CampusContentReference) -> RoutePreviewTarget? {
        guard let entry = merchants.first(where: { $0.reference?.id == reference.id }),
              let feature = snapshot?.document.features.first(where: { $0.id == entry.placeID }) else { return nil }
        return .place(id: feature.id, name: feature.name, frameID: feature.frameId)
    }

    func setPlacement(_ placement: TemporaryCampusPlacement, frameID: String) {
        guard snapshot?.document.frames.first(where: { $0.id == frameID })?.bindings["mapkit"] == nil else { return }
        guard placements[frameID] != placement else { return }
        placements[frameID] = placement
        if frameID == selectedFrameID { rebuildDrawing() }
    }

    private func rebuildDrawing() {
        guard let document = snapshot?.document,
              let frame = document.frames.first(where: { $0.id == selectedFrameID }) else {
            drawing = nil
            return
        }
        drawing = CampusDrawingData(document: document, frame: frame, placement: placements[frame.id])
    }

    @concurrent private static func validate(_ document: CamapDocument) async throws {
        try Task.checkCancellation()
        try Camap.validate(document)
    }

    func loadIfNeeded() async {
        guard let userID else { return }
        await load(userID: userID)
    }

    func load(userID: Int, force: Bool = false) async {
        bind(userID: userID)
        guard !isLoading, force || snapshot == nil || needsMapCheck else { return }
        let ticket = generation
        isLoading = true
        errorMessage = nil
        defer {
            if ticket == generation {
                isLoading = false
                if !needsMapCheck { retryWhenOnline = false }
            }
        }
        do {
            let schoolID: Int
            if let sync = client.publicMap {
                needsMapCheck = true
                damagedCache = false
                let result = try await synchronize(sync, ticket: ticket)
                try Task.checkCancellation()
                guard ticket == generation else { return }
                needsMapCheck = false
                guard let synced = result else { return }
                install(synced)
                lastMapCheck = Date()
                schoolID = synced.schoolID
            } else {
                // Preview and offline tests supply the existing in-memory document client.
                schoolID = try await client.school()
                try Task.checkCancellation()
                guard ticket == generation else { return }
                let response = try await client.fetch(schoolID, snapshot?.schoolID == schoolID ? snapshot?.etag : nil)
                try Task.checkCancellation()
                guard ticket == generation else { return }
                switch response {
                case .unchanged:
                    guard snapshot?.schoolID == schoolID else { throw APIClientError.invalidResponse }
                case .document(let new):
                    try await Self.validate(new.document)
                    try Task.checkCancellation()
                    guard ticket == generation else { return }
                    install(new)
                }
            }
            if let fetch = client.merchants {
                do {
                    let catalog = try await fetch(schoolID)
                    try Task.checkCancellation()
                    guard ticket == generation, let snapshot else { return }
                    guard catalog.matches(snapshot) else {
                        throw APIClientError.invalidPayload(String(localized: "商户与地图版本不一致，请刷新地图"))
                    }
                    merchants = catalog.validatedEntries(in: snapshot)
                    merchantError = nil
                } catch is CancellationError { }
                catch {
                    if ticket == generation {
                        merchants = []
                        merchantError = error.localizedDescription
                    }
                }
            }
        } catch is CancellationError { }
        catch {
            guard ticket == generation, !Task.isCancelled else { return }
            guard client.publicMap != nil else { errorMessage = error.localizedDescription; return }
            retryWhenOnline = error is URLError
            if damagedCache, snapshot == nil {
                errorMessage = String(localized: "校园地图校验失败，请重新同步")
            } else if error is URLError {
                errorMessage = snapshot == nil ? String(localized: "离线，暂无已同步的校园地图") : String(localized: "离线，正在显示上次核验的校园地图")
            } else {
                switch error as? MapSyncError {
                case .storage: errorMessage = String(localized: "无法保存校园地图，请检查可用空间")
                case .changed: errorMessage = String(localized: "地图版本已变化，请重试")
                case .http: errorMessage = String(localized: "学校地图服务暂不可用，请重试")
                default: errorMessage = String(localized: "校园地图校验失败，请重新同步")
                }
            }
        }
    }

    private func synchronize(_ sync: PublicCampusMapSync, ticket: UUID) async throws -> CampusMapSnapshot? {
        let task = Task { [weak self] in
            try await sync.refresh { update in
                guard let self, ticket == self.generation else { return }
                switch update {
                case .cached(let map, let date):
                    self.install(map)
                    self.lastMapCheck = date
                case .invalidCache:
                    self.damagedCache = true
                case .clear(let state):
                    self.clearMap()
                    self.publicationState = state
                }
            }
        }
        mapTask = task
        defer { if ticket == generation { mapTask = nil } }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func install(_ new: CampusMapSnapshot) {
        if client.publicMap != nil {
            publicationState = .published
            if let current = snapshot, current.hash == new.hash, current.schoolID == new.schoolID,
               current.document.masterId == new.document.masterId,
               current.document.baseRevision == new.document.baseRevision { return }
        }
        let changed = snapshot?.document != new.document || snapshot?.hash != new.hash
        snapshot = new
        if changed {
            placements = [:]
            focusRequest = nil
            merchants = []
            merchantError = nil
            selectedFrameID = new.document.frames.first(where: { $0.id == selectedFrameID })?.id ?? new.document.frames.first?.id
            revision = UUID()
        }
    }

    private func clearMap() {
        snapshot = nil
        lastMapCheck = nil
        placements = [:]
        focusRequest = nil
        merchants = []
        merchantError = nil
        selectedFrameID = nil
        revision = UUID()
    }
}
