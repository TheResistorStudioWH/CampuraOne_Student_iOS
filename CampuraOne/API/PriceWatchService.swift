import Foundation

extension PriceWatchStore {
    static let shared = PriceWatchStore(repository: repository, apiBaseURL: APIConfig.baseURL,
        scopeChanged: { PromotionLiveActivityController.shared.bind(scope: $0) },
        promotionRemoved: { scope, id in Task { await PromotionLiveActivityController.shared.stop(scope: scope, saleID: id) } },
        openPromotion: { ContentBrowserStore.shared.open(.promotion($0)) })

    private static var repository: any PriceWatchRepository {
        #if DEMO
        DemoPriceWatchRepository()
        #else
        LocalPriceWatchRepository()
        #endif
    }
}

#if DEMO
/// Screenshot fixtures stay in the Demo process and never enter production storage.
@MainActor
private final class DemoPriceWatchRepository: PriceWatchRepository {
    private var snapshots: [PriceWatchScope: PriceWatchSnapshot] = [:]

    func load(scope: PriceWatchScope) throws -> PriceWatchSnapshot {
        if let saved = snapshots[scope] { return saved }
        let now = Date()
        let calendar = Calendar(identifier: .gregorian)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: now)! }
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json", subdirectory: "Marketing"),
              let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
              let products = catalog["products"] as? [[String: Any]],
              let shops = catalog["shops"] as? [[String: Any]] else { return .init() }
        var result = PriceWatchSnapshot()
        for (index, row) in products.enumerated() {
            guard let id = row["productID"] as? Int, let price = row["price"] as? Double,
                  let title = row["productName"] as? String else { continue }
            let name = title.replacingOccurrences(of: "【演示】", with: "")
            let merchant = shops.first { $0["shopID"] as? Int == row["mainShopID"] as? Int }?["shopName"] as? String ?? String(localized: "校园商家")
            let baseline = price + Double(index + 2)
            result.products.append(.init(id: id, title: name, merchantName: merchant,
                                         priceAtFollow: Decimal(baseline), followedAt: day(-13)))
            let prices = [baseline, baseline, baseline + 1, baseline, baseline - 1, price, price]
            result.priceHistory = (result.priceHistory ?? []) + prices.enumerated().map {
                PriceWatchPoint(productID: id, date: day(-12 + $0.offset * 2), price: $0.element)
            }
            result.notices.append(.init(id: "demo-drop-\(id)", kind: .priceDrop, targetID: id,
                title: String(localized: "\(String(describing: name))降价了"), message: String(localized: "\(String(describing: merchant)) · ¥\(String(describing: Int(baseline))) → ¥\(String(describing: Int(price)))，比关注时便宜 ¥\(String(describing: index + 2))"),
                occurredAt: now.addingTimeInterval(Double(-index * 1800))))
        }
        for row in catalog["promotions"] as? [[String: Any]] ?? [] {
            guard let id = row["saleID"] as? Int, let rule = row["saleRule"] as? String else { continue }
            let title = rule.replacingOccurrences(of: "【演示】", with: "").components(separatedBy: "；").first ?? rule
            let product = products.first { $0["productID"] as? Int == row["productID"] as? Int }
            let merchant = shops.first { $0["shopID"] as? Int == product?["mainShopID"] as? Int }?["shopName"] as? String ?? String(localized: "校园商家")
            result.promotions.append(.init(id: id, title: title, merchantName: merchant,
                startsAt: APIDate.parse(row["startTime"] as? String ?? "") ?? day(-1),
                endsAt: APIDate.parse(row["endTime"] as? String ?? ""), followedAt: day(-2)))
            result.notices.append(.init(id: "demo-sale-\(id)", kind: .promotion, targetID: id,
                title: String(localized: "\(String(describing: merchant))上新优惠"), message: title, occurredAt: now.addingTimeInterval(-3600)))
        }
        snapshots[scope] = result
        return result
    }

    func save(_ snapshot: PriceWatchSnapshot, scope: PriceWatchScope) throws { snapshots[scope] = snapshot }
}
#endif
