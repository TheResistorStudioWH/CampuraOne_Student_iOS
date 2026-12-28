import CamapKit
import Foundation

/// All data comes from Server's synthetic PER-246 fixtures. No live school,
/// student account, URL cache or external service is used.
nonisolated private let origin = "https://campus.example.invalid"
nonisolated private let endpoint = "/api/download/campus_map.php"

private struct Reply: Sendable {
    let code: Int
    let body: Data
    let format: String
    var etag: String?
    var snapshot: String?
    var mime = "application/json"
    var expectedValidator: String?
    var suspend = false

    init(_ status: Int, body: Data = Data(), format: String = "manifest") {
        code = status
        self.body = body
        self.format = format
    }

    static var offline: Reply { Reply(-1) }
    func withValidator(_ value: String?) -> Reply {
        var copy = self
        copy.expectedValidator = value
        return copy
    }
}

private struct Version {
    let info: PublicCampusMapManifest
    let json: Data
    var manifest: Reply {
        var reply = Reply(200, body: json)
        reply.etag = info.etag
        reply.snapshot = info.snapshot
        return reply
    }
    var confirmed: Reply {
        var reply = Reply(304)
        reply.etag = info.etag
        reply.expectedValidator = info.etag
        reply.snapshot = info.snapshot
        return reply
    }
    func package(_ bytes: Data) -> Reply {
        var reply = Reply(200, body: bytes, format: "camap")
        reply.mime = PublicCampusMapManifest.mediaType
        reply.etag = info.mapETag
        reply.snapshot = info.snapshot
        return reply
    }

    init(_ data: Data) throws {
        json = data
        info = try PublicCampusMapManifest.read(data, endpoint: endpoint)
    }
    func changing(_ field: String, to value: Any) throws -> Data {
        var object = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        var data = object["data"] as! [String: Any]
        if field.hasPrefix("resource.") {
            var resource = data["resource"] as! [String: Any]
            resource[String(field.dropFirst(9))] = value
            data["resource"] = resource
        } else {
            data[field] = value
        }
        object["data"] = data
        return try JSONSerialization.data(withJSONObject: object)
    }
}

private actor School {
    private var replies: [Reply]
    private var held: CheckedContinuation<Void, Never>?
    private var requests = 0
    private var packages = 0
    private var bytes = 0

    init(_ replies: [Reply]) { self.replies = replies }
    var isWaiting: Bool { held != nil }
    func release() { held?.resume(); held = nil }

    func get(_ request: URLRequest, limit: Int) async throws -> (Data, HTTPURLResponse) {
        precondition(!replies.isEmpty, "Unexpected request")
        let reply = replies.removeFirst()
        let url = request.url!
        precondition(request.httpMethod == "GET" && !request.httpShouldHandleCookies)
        precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
        precondition(request.value(forHTTPHeaderField: "Cookie") == nil)
        precondition(request.value(forHTTPHeaderField: "If-None-Match") == reply.expectedValidator)
        let suffix = reply.format == "manifest" ? "" : "&schoolID=1&snapshot=\(reply.snapshot!)"
        precondition(url.absoluteString == origin + endpoint + "?format=" + reply.format + suffix)
        precondition(limit <= Camap.maximumBytes)
        requests += 1
        if reply.format == "camap" { packages += 1; bytes += reply.body.count }
        if reply.suspend { await withCheckedContinuation { held = $0 } }
        if reply.code < 0 { throw URLError(.notConnectedToInternet) }
        var fields = ["Content-Type": reply.mime]
        fields["ETag"] = reply.etag
        fields["X-Campura-Snapshot"] = reply.snapshot
        return (reply.body, HTTPURLResponse(url: url, statusCode: reply.code, httpVersion: nil, headerFields: fields)!)
    }

    func check(_ expectedPackages: Int, expectedBytes: Int? = nil) {
        precondition(replies.isEmpty && packages == expectedPackages)
        if let expectedBytes { precondition(bytes == expectedBytes) }
        print("HTTP \(requests), packages \(packages), package bytes \(bytes)")
    }
}

@main @MainActor struct PublicCampusMapChecks {
    static func main() async throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fixtures = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        func fixture(_ name: String) throws -> Data { try Data(contentsOf: fixtures.appendingPathComponent(name)) }
        let one = try Version(fixture("published-1.json"))
        let two = try Version(fixture("published-2.json"))
        let empty = try Version(fixture("empty.json"))
        let down = try Version(fixture("withdrawn.json"))
        let zip1 = try fixture("campus-1.camap"), zip2 = try fixture("campus-2.camap")
        let first = [one.manifest, one.package(zip1), one.confirmed]
        let second = [two.manifest, two.package(zip2), two.confirmed]
        let file = directory.appendingPathComponent("CampuraPublicMaps-v1")
            .appendingPathComponent(PublicCampusMapManifest.digest(Data(origin.utf8)) + ".plist")
        func make(_ server: School, source: String = origin, root: URL? = nil) throws -> CampusMapStore {
            let sync = try PublicCampusMapSync.school(origin: source, directory: root ?? directory) {
                try await server.get($0, limit: $1)
            }
            return CampusMapStore(client: .init(school: { fatalError("No student profile") },
                fetch: { _, _ in fatalError("No unverified JSON fallback") }, publicMap: sync))
        }
        func run(_ replies: [Reply], _ downloads: Int, bytes: Int? = nil) async throws -> CampusMapStore {
            let server = School(replies)
            let store = try make(server)
            await store.load(userID: 17)
            precondition(!store.isLoading)
            await server.check(downloads, expectedBytes: bytes)
            return store
        }
        func expect(_ store: CampusMapStore, _ version: Version) {
            precondition(store.snapshot?.etag == version.info.mapETag)
            precondition(store.snapshot?.document.baseRevision == version.info.revision)
            precondition(store.snapshot?.document.masterId == version.info.masterId)
            precondition(store.lastMapCheck != nil && store.snapshot?.document.features.count == 4)
            // The synthetic frame has no GPS calibration. Project only for display.
            let frame = store.snapshot!.document.frames[0]
            store.setPlacement(.init(longitude: 121, latitude: 14, localAnchor: Point(0, 0)), frameID: frame.id)
            precondition(store.drawing?.outlines.isEmpty == false && store.drawing?.calibrated == false)
        }

        switch CommandLine.arguments[3] {
        case "install":
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let start = try await run([.offline], 0)
            precondition(start.snapshot == nil && start.errorMessage != nil)
            let unlisted = try await run([empty.manifest], 0)
            precondition(unlisted.snapshot == nil && unlisted.publicationState == .empty)
            let unwritable = directory.appendingPathComponent("not-a-directory")
            try Data().write(to: unwritable)
            let diskFailure = try make(School(first), root: unwritable)
            await diskFailure.load(userID: 17)
            precondition(diskFailure.snapshot == nil && diskFailure.errorMessage != nil)
            let extra = try Version(one.changing("unexpected", to: "must-not-persist"))
            let installed = try await run([extra.manifest, one.package(zip1), one.confirmed], 1, bytes: 1580)
            expect(installed, one)
            let original = try Data(contentsOf: file)
            precondition(original.range(of: Data("must-not-persist".utf8)) == nil)
            expect(try await run([one.confirmed], 0, bytes: 0), one)
            expect(try await run([one.manifest.withValidator(one.info.etag)], 0), one)
            let unchanged = try Data(contentsOf: file)
            precondition(unchanged == original, "304 must not replace the package")
            let interrupted = try await run([two.manifest.withValidator(one.info.etag),
                                              two.package(zip2.prefix(64)), .offline], 1)
            expect(interrupted, one)
            let preserved = try Data(contentsOf: file)
            precondition(interrupted.errorMessage != nil && preserved == original)
            print("PASS install, 304 and interrupted update")
        case "restart":
            // This invocation is a separate OS process, reusing only the cache directory.
            var stall = Reply.offline.withValidator(one.info.etag)
            stall.suspend = true
            let server = School([stall])
            let store = try make(server)
            let request = Task { await store.load(userID: 18) }
            while !(await server.isWaiting) { await Task.yield() }
            expect(store, one)
            precondition(store.isLoading, "Verified drawing must be visible before network completion")
            await server.release()
            await request.value
            precondition(store.retryWhenOnline)
            let other = try PublicCampusMapSync.school(origin: "https://other.example.invalid", directory: directory) { req, _ in
                precondition(req.url?.host == "other.example.invalid")
                precondition(req.value(forHTTPHeaderField: "If-None-Match") == nil)
                throw URLError(.notConnectedToInternet)
            }
            do {
                _ = try await other.refresh { _ in fatalError("Different origin reused a record") }
                preconditionFailure()
            } catch is URLError {}
            for code in [400, 404, 422, 503] {
                let failed = try await run([Reply(code).withValidator(one.info.etag)], 0)
                expect(failed, one)
                precondition(failed.errorMessage != nil)
            }
            var corrupt = zip2
            corrupt[100] ^= 1
            var wrongTag = two.package(zip2)
            wrongTag.etag = one.info.mapETag
            var wrongMime = two.package(zip2)
            wrongMime.mime = "text/html"
            var conflict = Reply(409, body: try fixture("stale-snapshot.json"), format: "camap")
            conflict.snapshot = two.info.snapshot
            for bad in [two.package(corrupt), two.package(zip1), wrongTag, wrongMime, conflict] {
                let failed = try await run([two.manifest.withValidator(one.info.etag), bad, .offline], 1)
                expect(failed, one)
            }
            let broken = try Version(two.changing("resource.sha256", to: PublicCampusMapManifest.digest(corrupt)))
            let invalid = try await run([broken.manifest.withValidator(one.info.etag),
                                         broken.package(corrupt), .offline], 1)
            expect(invalid, one) // Outer digest matches, SDK rejects the broken container.
            for (key, value) in [("resource.path", "https://other.invalid/map" as Any),
                                 ("scope", "student"), ("syncVersion", 2), ("resourceId", "draft"),
                                 ("instanceId", "invalid"), ("resource.bytes", Camap.maximumBytes + 1),
                                 ("resource.formatVersion", "0.2.0"), ("resource.mediaType", "text/html"),
                                 ("resource.sha256", "bad"), ("schoolID", 0)] {
                let bad = try two.changing(key, to: value)
                do { _ = try PublicCampusMapManifest.read(bad, endpoint: endpoint); preconditionFailure(key) }
                catch MapSyncError.invalidManifest {}
            }
            let wrongRevision = try Version(two.changing("revision", to: 3))
            let wrongMaster = try Version(two.changing("masterId", to: UUID().uuidString))
            for mismatched in [wrongRevision, wrongMaster] {
                let failed = try await run([mismatched.manifest.withValidator(one.info.etag),
                                            mismatched.package(zip2), mismatched.manifest], 1)
                expect(failed, one)
                precondition(failed.errorMessage != nil)
            }
            let newer = try await run([two.manifest.withValidator(one.info.etag), conflict] + second, 2)
            expect(newer, two)
            precondition(newer.errorMessage == nil)
            print("PASS cold restore, origin, errors, ZIP and 409 recovery")
        case "withdraw":
            expect(try await run([.offline.withValidator(two.info.etag)], 0), two)
            let withdrawn = try await run([down.manifest.withValidator(two.info.etag)], 0)
            precondition(withdrawn.snapshot == nil && withdrawn.publicationState == .withdrawn)
            let record = try Data(contentsOf: file)
            precondition(record.range(of: zip2) == nil)
            print("PASS withdrawal")
        case "races":
            let cold = try await run([.offline], 0)
            precondition(cold.publicationState == .withdrawn && cold.snapshot == nil)
            var noCache = one.confirmed
            noCache.expectedValidator = nil
            let raced = try await run([noCache, one.manifest, one.package(zip1),
                                       two.manifest.withValidator(one.info.etag), two.package(zip2), two.confirmed], 2)
            expect(raced, two)
            try FileManager.default.removeItem(at: file)
            let evicted = try await run([.offline], 0)
            precondition(evicted.snapshot == nil)
            expect(try await run(second, 1), two)
            var damaged = try Data(contentsOf: file)
            let range = damaged.range(of: zip2)!
            damaged[range.lowerBound + 100] ^= 1
            try damaged.write(to: file, options: .atomic)
            let lost = try await run([.offline], 0)
            precondition(lost.snapshot == nil && lost.errorMessage != nil)
            expect(try await run(first, 1), one)
            let removed = try await run([two.manifest.withValidator(one.info.etag), two.package(zip2),
                                         down.manifest.withValidator(two.info.etag)], 1)
            precondition(removed.snapshot == nil && removed.publicationState == .withdrawn)
            expect(try await run(first, 1), one)
            let replacement = try Version(two.changing("instanceId", to: String(repeating: "f", count: 64)))
            let replaced = try await run([replacement.manifest.withValidator(one.info.etag),
                                          replacement.package(zip2.prefix(64)), .offline], 1)
            precondition(replaced.snapshot == nil && !FileManager.default.fileExists(atPath: file.path))
            var late = one.package(zip1)
            late.suspend = true
            let delayed = School([one.manifest, late, down.manifest])
            let store = try make(delayed)
            let request = Task { await store.load(userID: 19) }
            while !(await delayed.isWaiting) { await Task.yield() }
            store.bind(userID: 20)
            await store.load(userID: 20)
            await delayed.release()
            await request.value
            precondition(store.snapshot == nil && store.publicationState == .withdrawn)
            let restart = try await run([.offline], 0)
            precondition(restart.publicationState == .withdrawn && restart.snapshot == nil)
            print("PASS supersession, eviction, corruption, changed instance, late download")
        default: fatalError("Unknown phase")
        }
    }
}
