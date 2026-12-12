import Foundation

/// MySQL advertisement DATETIME values use the server's Asia/Shanghai time zone.
/// Offset-bearing ISO dates already represent an absolute instant.
nonisolated enum AdvertisementDate {
    static func parse(_ text: String?) -> Date? {
        APIDate.parse(text, allowAlternates: false)
    }
}
