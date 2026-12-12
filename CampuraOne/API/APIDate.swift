import Foundation
import Synchronization

/// Timezone-free MySQL dates use Asia/Shanghai. ISO values carry their own offset.
nonisolated enum APIDate {
    // ISO8601DateFormatter is not Sendable. Configure each variant once and
    // serialize its use, including calls from background decoders.
    private static let fractional = Mutex(makeISO(fractional: true))
    private static let standard = Mutex(makeISO(fractional: false))
    private static let sql = formatter("yyyy-MM-dd HH:mm:ss")
    private static let alternates = ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd",
                                     "yyyy/MM/dd HH:mm:ss", "yyyy/MM/dd"].map(formatter)

    private static func makeISO(fractional: Bool) -> ISO8601DateFormatter {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = fractional ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return iso
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let result = DateFormatter()
        result.locale = Locale(identifier: "en_US_POSIX")
        result.calendar = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "Asia/Shanghai")
        result.isLenient = false
        result.dateFormat = format
        return result
    }

    static func parse(_ text: String?) -> Date? {
        parse(text, allowAlternates: true)
    }

    static func parse(_ text: String?, allowAlternates: Bool) -> Date? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        if let value = fractional.withLock({ $0.date(from: text) }) { return value }
        if let value = standard.withLock({ $0.date(from: text) }) { return value }
        // Round-trip checks reject invalid dates and noncanonical SQL formats.
        if let value = sql.date(from: text), sql.string(from: value) == text { return value }
        guard allowAlternates else { return nil }
        for formatter in alternates {
            if let date = formatter.date(from: text), formatter.string(from: date) == text {
                return date
            }
        }
        return nil
    }
}
