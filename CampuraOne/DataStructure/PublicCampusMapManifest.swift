import CamapKit
import CryptoKit
import Foundation

/// PER-246. The manifest validator, the existing navigation mapHash, and
/// the checksum of the ZIP are three different values.
nonisolated struct PublicCampusMapManifest: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable { case published, empty, withdrawn }
    struct Resource: Codable, Equatable, Sendable {
        let path: String
        let mediaType: String
        let formatVersion: String
        let bytes: Int
        let sha256: String
    }

    let syncVersion: Int
    let scope: String
    let resourceId: String
    let instanceId: String
    let schoolID: Int
    let state: State
    let snapshot: String
    let masterId: String?
    let revision: Int
    let mapHash: String?
    let resource: Resource?

    var etag: String { "\"\(snapshot)\"" }
    var mapETag: String? { mapHash.map { "\"\($0)\"" } }
    static let mediaType = "application/vnd.campura.camap"
    static let maximumManifestBytes = 64 * 1024

    private struct Envelope: Decodable {
        let code: Int
        let data: PublicCampusMapManifest
    }

    static func read(_ data: Data, endpoint: String) throws -> Self {
        guard data.count <= maximumManifestBytes,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.code == 200 else { throw MapSyncError.invalidManifest }
        let item = envelope.data
        guard item.syncVersion == 1, item.scope == "public", item.resourceId == "campus_map",
              item.schoolID > 0, isDigest(item.instanceId), isDigest(item.snapshot) else {
            throw MapSyncError.invalidManifest
        }
        switch item.state {
        case .published:
            guard let master = item.masterId, UUID(uuidString: master) != nil,
                  item.revision > 0, let hash = item.mapHash, isDigest(hash),
                  let resource = item.resource, resource.formatVersion == Camap.version,
                  resource.mediaType == mediaType, (1...Camap.maximumBytes).contains(resource.bytes),
                  isDigest(resource.sha256),
                  resource.path == "\(endpoint)?format=camap&schoolID=\(item.schoolID)&snapshot=\(item.snapshot)"
            else { throw MapSyncError.invalidManifest }
        case .empty, .withdrawn:
            // Missing fields in a partial response must never authorize a deletion.
            guard item.revision == 0,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let fields = object["data"] as? [String: Any],
                  fields["masterId"] is NSNull, fields["mapHash"] is NSNull, fields["resource"] is NSNull
            else { throw MapSyncError.invalidManifest }
        }
        return item
    }

    func cacheData() throws -> Data {
        let encoded = try JSONEncoder().encode(self)
        guard var data = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] else {
            throw MapSyncError.invalidManifest
        }
        if state != .published {
            data["masterId"] = NSNull()
            data["mapHash"] = NSNull()
            data["resource"] = NSNull()
        }
        return try JSONSerialization.data(withJSONObject: ["code": 200, "data": data], options: [.sortedKeys])
    }

    func sameInstance(as other: Self) -> Bool {
        schoolID == other.schoolID && instanceId == other.instanceId
    }

    func verify(_ bytes: Data) throws -> CampusMapSnapshot {
        guard let resource, bytes.count == resource.bytes, Self.digest(bytes) == resource.sha256,
              let document = try? Camap.decode(bytes),
              document.masterId == masterId, document.baseRevision == revision else {
            throw MapSyncError.invalidPackage
        }
        // Camap.decode verifies ZIP entries, CRC, inner document bytes, schema and geometry.
        return CampusMapSnapshot(schoolID: schoolID, document: document, etag: mapETag)
    }

    static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func isDigest(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

nonisolated enum MapSyncError: Error, Equatable {
    case invalidManifest, invalidPackage, changed, storage, http(Int)
}
