import CamapKit
import Foundation

/// Anonymous same-origin transport, independent of APIClient's student session.
/// A new task cannot inherit a cookie, cached response or redirect destination.
nonisolated final class PublicMapTransport: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 60
        return URLSession(configuration: configuration, delegate: PublicMapTransport(), delegateQueue: nil)
    }()

    static func get(_ request: URLRequest, limit: Int) async throws -> (Data, HTTPURLResponse) {
        let (stream, response) = try await session.bytes(for: request)
        defer { stream.task.cancel() }
        guard let http = response as? HTTPURLResponse else { throw MapSyncError.invalidManifest }
        guard http.statusCode == 200 else { return (Data(), http) }

        // Count decoded bytes, not Content-Length (the school proxy may compress).
        let task = stream.task
        return try await withTaskCancellationHandler {
            var bytes: [UInt8] = []
            bytes.reserveCapacity(min(limit, 256 * 1024))
            for try await byte in stream {
                guard bytes.count < limit else { throw MapSyncError.invalidPackage }
                if bytes.count.isMultiple(of: 16384) { try Task.checkCancellation() }
                bytes.append(byte)
            }
            return (Data(bytes), http)
        } onCancel: { task.cancel() }
    }
}

/// One actor per configured school origin. Only a complete, re-confirmed public
/// package can replace the previous record. No draft, merchant or student data.
actor PublicCampusMapSync {
    typealias Transport = @Sendable (URLRequest, Int) async throws -> (Data, HTTPURLResponse)
    typealias Manifest = PublicCampusMapManifest
    enum Update: Sendable {
        case cached(CampusMapSnapshot, Date)
        case invalidCache
        case clear(Manifest.State?)
    }
    typealias Report = @MainActor @Sendable (Update) -> Void

    private struct Record: Codable {
        let origin: String
        let manifest: Data
        let manifestDigest: String
        let archive: Data
    }

    private struct Publication {
        let manifest: Manifest
        let raw: Data
    }

    private struct Cached {
        let publication: Publication
        let archive: Data
        let map: CampusMapSnapshot?
        let date: Date
    }

    private let origin: String
    private let endpoint: String
    private let file: URL
    private let get: Transport
    private var operation = UUID()
    private var previous: Manifest?

    @MainActor static func school(
        origin: String,
        directory: URL = URL.cachesDirectory,
        transport: @escaping Transport = { try await PublicMapTransport.get($0, limit: $1) }
    ) throws -> PublicCampusMapSync {
        let normalized = try APIConfig.normalizedBaseURL(origin)
        let endpoint = APIConfig.api_download(APIConfig.DLPath.campusMap, baseURL: "")
        return PublicCampusMapSync(origin: normalized, endpoint: endpoint, directory: directory, transport: transport)
    }

    private init(origin: String, endpoint: String, directory: URL, transport: @escaping Transport) {
        self.origin = origin
        self.endpoint = endpoint
        self.get = transport
        self.file = directory.appendingPathComponent("CampuraPublicMaps-v1", isDirectory: true)
            .appendingPathComponent(Manifest.digest(Data(origin.utf8)) + ".plist")
    }

    /// Report the verified disk copy before the first network suspension.
    /// An explicit empty/withdrawn state also survives an offline restart.
    func refresh(report: Report) async throws -> CampusMapSnapshot? {
        try Task.checkCancellation()
        let ticket = UUID()
        operation = ticket
        var cache: Cached?
        do {
            cache = try read()
        } catch {
            await report(.invalidCache)
        }
        try check(ticket)
        if let cache {
            previous = cache.publication.manifest
            if let map = cache.map {
                await report(.cached(map, cache.date))
            } else {
                await report(.clear(cache.publication.manifest.state))
            }
        }
        try check(ticket)

        // A lost file, corrupt copy, or tombstone never authorizes a 304.
        let validator = cache?.map == nil ? nil : cache?.publication
        var next: Publication?
        var rejected: Manifest?
        for attempt in 0..<3 {
            var downloading: Manifest?
            do {
                let current: Publication
                if let next { current = next }
                else { current = try await manifest(matching: attempt == 0 ? validator : nil, ticket: ticket) }
                next = nil
                let info = current.manifest

                if let previous, previous.snapshot == info.snapshot, previous != info {
                    throw MapSyncError.invalidManifest
                }
                if info.state != .published {
                    try await clear(current, ticket: ticket, report: report)
                    return nil
                }
                if try await isolateIfNeeded(info, ticket: ticket, report: report) { cache = nil }
                // Re-read after a failed verification but don't fetch the same bad ZIP repeatedly.
                if rejected == info { throw MapSyncError.invalidPackage }
                if let old = previous, old.state == .published, old.masterId == info.masterId {
                    guard info.revision >= old.revision,
                          info.revision != old.revision || info.mapHash == old.mapHash else {
                        throw MapSyncError.changed
                    }
                }
                if let cache, let map = cache.map, cache.publication.manifest == info {
                    // A check is not a new publication. Never rewrite the ZIP on 304.
                    try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
                    return map
                }
                downloading = info
                let bytes: Data
                if let cache, let resource = info.resource,
                   resource.sha256 == cache.publication.manifest.resource?.sha256 {
                    bytes = cache.archive
                } else {
                    bytes = try await download(info, ticket: ticket)
                }
                let map = try info.verify(bytes)
                downloading = nil
                try check(ticket)
                let latest = try await manifest(matching: current, ticket: ticket)
                guard latest.manifest == info else {
                    if latest.manifest.state != .published {
                        try await clear(latest, ticket: ticket, report: report)
                        return nil
                    }
                    if try await isolateIfNeeded(latest.manifest, ticket: ticket, report: report) { cache = nil }
                    next = latest
                    throw MapSyncError.changed
                }
                try check(ticket)
                try write(current, archive: bytes)
                previous = info
                return map
            } catch let error as MapSyncError where error == .changed || error == .invalidPackage {
                try check(ticket)
                guard attempt < 2 else { throw error }
                if error == .invalidPackage {
                    guard let downloading else { throw error }
                    rejected = downloading
                }
            }
        }
        throw MapSyncError.changed
    }

    private func check(_ ticket: UUID) throws {
        try Task.checkCancellation()
        guard operation == ticket else { throw CancellationError() }
    }

    private func request(path: String, etag: String?, limit: Int, ticket: UUID) async throws -> (Data, HTTPURLResponse) {
        try check(ticket)
        guard let url = URL(string: origin + path) else { throw MapSyncError.invalidManifest }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpShouldHandleCookies = false
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        request.setValue(path.hasSuffix("?format=manifest") ? "application/json" : Manifest.mediaType,
                         forHTTPHeaderField: "Accept")
        let (data, http) = try await get(request, limit)
        try check(ticket)
        guard http.url == url, data.count <= limit else { throw MapSyncError.invalidPackage }
        if http.statusCode == 409 { throw MapSyncError.changed }
        guard http.statusCode == 200 || http.statusCode == 304 else { throw MapSyncError.http(http.statusCode) }
        return (data, http)
    }

    private func manifest(matching prior: Publication?, ticket: UUID) async throws -> Publication {
        let (bytes, response) = try await request(path: endpoint + "?format=manifest", etag: prior?.manifest.etag,
                                                  limit: Manifest.maximumManifestBytes, ticket: ticket)
        let tag = response.value(forHTTPHeaderField: "ETag")
        let snapshot = response.value(forHTTPHeaderField: "X-Campura-Snapshot")
        if response.statusCode == 304 {
            guard let prior, bytes.isEmpty, tag == prior.manifest.etag, snapshot == prior.manifest.snapshot else {
                throw MapSyncError.changed
            }
            return prior
        }
        guard response.mimeType == "application/json" else { throw MapSyncError.invalidManifest }
        let item = try Manifest.read(bytes, endpoint: endpoint)
        guard tag == item.etag, snapshot == item.snapshot else { throw MapSyncError.changed }
        if let prior, prior.manifest.snapshot == item.snapshot, prior.manifest != item {
            throw MapSyncError.invalidManifest
        }
        // Persist only the public v1 fields, never extensions or envelope messages.
        return Publication(manifest: item, raw: try item.cacheData())
    }

    private func download(_ info: Manifest, ticket: UUID) async throws -> Data {
        guard let resource = info.resource else { throw MapSyncError.invalidManifest }
        let (bytes, response) = try await request(path: resource.path, etag: nil, limit: resource.bytes, ticket: ticket)
        guard response.statusCode == 200, response.mimeType == Manifest.mediaType,
              response.value(forHTTPHeaderField: "ETag") == info.mapETag,
              response.value(forHTTPHeaderField: "X-Campura-Snapshot") == info.snapshot
        else { throw MapSyncError.invalidPackage }
        return bytes
    }

    private func read() throws -> Cached? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let attributes = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])
        guard attributes.isRegularFile == true, let size = attributes.fileSize,
              size <= Camap.maximumBytes + Manifest.maximumManifestBytes + 4096 else { throw MapSyncError.storage }
        let raw = try Data(contentsOf: file, options: .mappedIfSafe)
        let record = try PropertyListDecoder().decode(Record.self, from: raw)
        guard record.origin == origin, Manifest.digest(record.manifest) == record.manifestDigest else {
            throw MapSyncError.storage
        }
        let info = try Manifest.read(record.manifest, endpoint: endpoint)
        let map: CampusMapSnapshot?
        if info.state == .published { map = try info.verify(record.archive) }
        else {
            guard record.archive.isEmpty else { throw MapSyncError.storage }
            map = nil
        }
        return Cached(publication: Publication(manifest: info, raw: record.manifest),
                      archive: record.archive, map: map, date: attributes.contentModificationDate ?? .distantPast)
    }

    private func write(_ publication: Publication, archive: Data) throws {
        let record = Record(origin: origin, manifest: publication.raw,
                            manifestDigest: Manifest.digest(publication.raw), archive: archive)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let encoded = try encoder.encode(record)
            // A cancellation during encoding cannot activate a pending download.
            // A confirmed withdrawal must still invalidate the previous package.
            if publication.manifest.state == .published { try Task.checkCancellation() }
            try encoded.write(to: file, options: .atomic)
        } catch is CancellationError { throw CancellationError() }
        catch { throw MapSyncError.storage }
    }

    /// The same origin can be reprovisioned. Hide the old drawing even when the
    /// replacement download fails or the cache volume has become read-only.
    private func isolateIfNeeded(_ info: Manifest, ticket: UUID, report: Report) async throws -> Bool {
        guard let previous, !previous.sameInstance(as: info) else { return false }
        self.previous = nil
        let removed = Result { try removePrevious() }
        await report(.clear(nil))
        try check(ticket)
        try removed.get()
        return true
    }

    private func removePrevious() throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do { try FileManager.default.removeItem(at: file) }
        catch { throw MapSyncError.storage }
    }

    private func clear(_ current: Publication, ticket: UUID, report: Report) async throws {
        previous = current.manifest
        do { try write(current, archive: Data()) }
        catch {
            // No space for a tombstone must not leave a verified old ZIP eligible.
            try? removePrevious()
            await report(.clear(current.manifest.state))
            throw MapSyncError.storage
        }
        await report(.clear(current.manifest.state))
        try check(ticket)
    }
}
