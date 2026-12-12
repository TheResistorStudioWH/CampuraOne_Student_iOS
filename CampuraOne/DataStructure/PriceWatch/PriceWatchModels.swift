import Foundation

nonisolated struct PriceWatchScope: Codable, Hashable {
    let apiBaseURL: String
    let userID: Int
    let schoolID: Int
    var userStorageKeyPrefix: String {
        "o\(encodedOrigin)-u\(userID)-"
    }
    /// Stable for UserDefaults and ActivityKit while remaining opaque in URLs.
    var storageKey: String { userStorageKeyPrefix + "s\(schoolID)" }

    private var encodedOrigin: String {
        Data(apiBaseURL.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

nonisolated struct WatchedProduct: Codable, Identifiable, Equatable {
    let id: Int
    let title: String
    let merchantName: String
    let priceAtFollow: Decimal
    let followedAt: Date
}

nonisolated struct WatchedPromotion: Codable, Identifiable, Equatable {
    let id: Int
    let title: String
    let merchantName: String
    let startsAt: Date
    let endsAt: Date?
    let followedAt: Date
}

/// These are supplied records, never inferred from a promotion's free-form rules.
nonisolated struct PriceWatchNotice: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case priceDrop, promotion }
    let id: String
    let kind: Kind
    let targetID: Int
    let title: String
    let message: String
    let occurredAt: Date
}

nonisolated struct PriceWatchSnapshot: Codable, Equatable {
    var products: [WatchedProduct] = []
    var promotions: [WatchedPromotion] = []
    var notices: [PriceWatchNotice] = []
    // Optional for compatibility with follows saved before price history existed.
    var priceHistory: [PriceWatchPoint]? = nil
}

nonisolated struct PriceWatchPoint: Codable, Identifiable, Equatable {
    let productID: Int
    let date: Date
    let price: Double
    var id: String { "\(productID)-\(date.timeIntervalSince1970)" }
}

nonisolated enum PromotionCountdownEligibility: Equatable {
    case available, disabled, alreadyStarted, ended, tooFar
    var message: String? {
        switch self {
        case .available: nil
        case .disabled: String(localized: "系统已关闭实时活动，可在设置中打开。")
        case .alreadyStarted: String(localized: "计划开始时间已到。")
        case .ended: String(localized: "活动已结束。")
        case .tooFar: String(localized: "距离开始较远，请在开始前 8 小时内开启。")
        }
    }
    static func evaluate(startsAt: Date, endsAt: Date?, now: Date, enabled: Bool) -> Self {
        if let endsAt, endsAt <= now { return .ended }
        if startsAt <= now { return .alreadyStarted }
        if startsAt.timeIntervalSince(now) >= 8 * 3600 { return .tooFar }
        return enabled ? .available : .disabled
    }
}
