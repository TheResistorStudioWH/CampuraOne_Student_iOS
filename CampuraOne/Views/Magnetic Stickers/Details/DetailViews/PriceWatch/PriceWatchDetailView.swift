import SwiftUI
import PetaKitUIX
import Charts

struct PriceWatchDetailView: DashboardDetailContent {
    static let tileDescriptor = DashboardTileDescriptor(id: "priceWatch", title: String(localized: "降价监控"), systemImage: "chart.line.downtrend.xyaxis")
    @ObservedObject var store: PriceWatchStore
    @State private var section = Section.products
    @State private var showsFilters = false
    @State private var showsFollows = true
    @State private var firstID: Int?
    @State private var secondID: Int?
    @State private var days = 14
    enum Section: CaseIterable {
        case products, promotions

        var title: LocalizedStringKey {
            switch self {
            case .products: "商品"
            case .promotions: "活动"
            }
        }
    }
    @MainActor init() { self.store = .shared }
    init(store: PriceWatchStore) { self.store = store }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(section == .products ? String(localized: "商品降价") : String(localized: "活动优惠")).font(.title3.bold())
                Spacer()
                Label("筛选", systemImage: "line.3.horizontal.decrease")
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Color.accentColor.opacity(0.1), in: Capsule())
                    .beButton { showsFilters = true }
            }
            if let message = store.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
            }
            if section == .products {
                if store.snapshot.products.isEmpty { empty(String(localized: "还没有关注的商品"), detail: String(localized: "在商品详情中点击“监控降价”，即可加入这里。"), symbol: "bag") }
                DisclosureGroup(String(localized: "关注商品 · \(String(describing: store.snapshot.products.count))"), isExpanded: $showsFollows) {
                    ForEach(store.snapshot.products) { product in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(product.title).font(.headline)
                                Text(product.merchantName).font(.caption).foregroundStyle(.secondary)
                                Text("关注时 \(String(describing: product.priceAtFollow.formatted(.currency(code: "CNY"))))")
                                    .font(.subheadline).foregroundStyle(.green)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .beButton { ContentBrowserStore.shared.open(.product(product.id)) }
                            removeButton(product.title) { store.removeProduct(product.id) }
                        }.padding(14).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                if !store.snapshot.products.isEmpty {
                    PriceWatchTrendCard(products: store.snapshot.products, history: store.snapshot.priceHistory ?? [],
                                        firstID: firstID, secondID: secondID, days: days)
                }
                noticeSection(kind: .priceDrop, title: String(localized: "降价提醒"), emptyText: String(localized: "暂无价格变化记录"))
            } else {
                if store.snapshot.promotions.isEmpty { empty(String(localized: "还没有关注的活动"), detail: String(localized: "在促销详情中关注活动，临近开始时可开启锁屏倒计时。"), symbol: "tag") }
                DisclosureGroup(String(localized: "关注活动 · \(String(describing: store.snapshot.promotions.count))"), isExpanded: $showsFollows) {
                    ForEach(store.snapshot.promotions) { event in
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(event.title).font(.headline).lineLimit(3)
                                    Text(event.merchantName).font(.caption).foregroundStyle(.secondary)
                                    Text(event.startsAt, format: .dateTime.month().day().hour().minute())
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .beButton { ContentBrowserStore.shared.open(.promotion(event.id)) }
                                removeButton(event.title) { store.removePromotion(event.id) }
                            }
                            PromotionCountdownButton(event: event)
                        }.padding(14).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                noticeSection(kind: .promotion, title: String(localized: "新促销提醒"), emptyText: String(localized: "暂无新促销记录"))
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showsFilters) {
            NavigationStack {
                Form {
                    Picker(String(localized: "查看内容"), selection: $section) {
                        ForEach(Section.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if section == .products {
                        Picker(String(localized: "时间范围"), selection: $days) {
                            Text("近 7 天").tag(7)
                            Text("近 14 天").tag(14)
                            Text("近 30 天").tag(30)
                        }
                        Picker(String(localized: "主要商品"), selection: $firstID) {
                            Text("默认商品").tag(nil as Int?)
                            ForEach(store.snapshot.products) { Text($0.title).tag(Optional($0.id)) }
                        }
                        Picker(String(localized: "对比商品"), selection: $secondID) {
                            Text("不对比").tag(nil as Int?)
                            ForEach(store.snapshot.products) { Text($0.title).tag(Optional($0.id)) }
                        }
                        Text("两条线表示各自的商品标价，促销满减不折算进价格。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("筛选").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showsFilters = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func empty(_ title: String, detail: String, symbol: String) -> some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(detail))
    }
    private func removeButton(_ title: String, action: @escaping () -> Void) -> some View {
        Image(systemName: "minus.circle").font(.title3).foregroundStyle(.secondary)
            .padding(6).contentShape(Rectangle()).beButton(action)
            .accessibilityLabel("取消关注\(String(describing: title))")
    }
    private func noticeSection(kind: PriceWatchNotice.Kind, title: String, emptyText: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            let notices = store.snapshot.notices.filter { $0.kind == kind }.sorted { $0.occurredAt > $1.occurredAt }
            if notices.isEmpty { Text(emptyText).font(.subheadline).foregroundStyle(.secondary) }
            ForEach(notices) { notice in
                VStack(alignment: .leading, spacing: 5) {
                    Label(notice.title, systemImage: kind == .priceDrop ? "arrow.down.right" : "tag.fill")
                        .foregroundStyle(kind == .priceDrop ? .green : .orange)
                    Text(notice.message).font(.subheadline).foregroundStyle(.secondary)
                    Text(notice.occurredAt, style: .date).font(.caption2).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .beButton {
                    ContentBrowserStore.shared.open(kind == .priceDrop ? .product(notice.targetID) : .promotion(notice.targetID))
                }
            }
        }
    }
}

private struct PriceWatchTrendCard: View {
    let products: [WatchedProduct]
    let history: [PriceWatchPoint]
    let firstID: Int?
    let secondID: Int?
    let days: Int
    @State private var selectedDate: Date?
    @ScaledMetric(relativeTo: .body) private var chartHeight = 200.0

    private var compared: [WatchedProduct] {
        guard let first = products.first(where: { $0.id == firstID }) ?? products.first else { return [] }
        return [first] + products.filter { $0.id == secondID && $0.id != first.id }
    }
    private func points(for product: WatchedProduct) -> [PriceWatchPoint] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? .distantPast
        return history.filter { $0.productID == product.id && $0.date >= cutoff && $0.price.isFinite && $0.price >= 0 }
            .sorted { $0.date < $1.date }
    }
    private var allPoints: [PriceWatchPoint] { compared.flatMap { points(for: $0) } }
    private var domain: ClosedRange<Double> {
        let values = allPoints.map(\.price)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let margin = max(1, (high - low) * 0.2)
        return max(0, low - margin)...(high + margin)
    }
    private func color(_ index: Int) -> Color { index == 0 ? .green : .orange }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(compared.count > 1 ? String(localized: "价格对比") : String(localized: "历史价格")).font(.headline)
                Spacer()
                Text("近 \(String(describing: days)) 天 · 元").font(.caption).foregroundStyle(.secondary)
            }
            ForEachWithIndex(compared, id: \.id) { index, product in
                summary(product, index: index)
            }
            if allPoints.isEmpty {
                Text("暂无价格变化记录").font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                chart
                Text(selectedDate == nil ? String(localized: "横轴是日期，纵轴是商品标价；拖动可查看当天价格。") : String(localized: "正在查看所选日期附近的记录，松开后可继续拖动。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 20))
        .onChange(of: firstID) { _, _ in selectedDate = nil }
        .onChange(of: secondID) { _, _ in selectedDate = nil }
        .onChange(of: days) { _, _ in selectedDate = nil }
    }

    private func summary(_ product: WatchedProduct, index: Int) -> some View {
        let values = points(for: product)
        let latest = values.last
        let selected = selectedDate.flatMap { date in
            values.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        } ?? latest
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: index == 0 ? "circle.fill" : "diamond.fill")
                    .font(.caption).foregroundStyle(color(index)).padding(.top, 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text(product.title).font(.subheadline.weight(.semibold))
                    Text(product.merchantName).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let selected {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(selected.price, format: .currency(code: "CNY"))
                            .font(.title3.bold()).monospacedDigit().foregroundStyle(color(index))
                        Text(selectedDate == nil ? String(localized: "最新记录") : selected.date.formatted(.dateTime.month().day()))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if let latest {
                let baseline = NSDecimalNumber(decimal: product.priceAtFollow).doubleValue
                let change = baseline - latest.price
                Text(change > 0 ? String(localized: "比关注时降了 \(String(describing: change.formatted(.currency(code: "CNY"))))") : change < 0 ? String(localized: "比关注时涨了 \(String(describing: (-change).formatted(.currency(code: "CNY"))))") : String(localized: "与关注时持平"))
                    .font(.caption.weight(.medium)).foregroundStyle(change > 0 ? Color.green : Color.secondary)
                if let minimum = values.map(\.price).min() {
                    Text("区间最低 \(String(describing: minimum.formatted(.currency(code: "CNY")))) · 关注时 \(String(describing: product.priceAtFollow.formatted(.currency(code: "CNY"))))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var chart: some View {
        Chart {
            ForEach(Array(compared.enumerated()), id: \.element.id) { index, product in
                ForEach(points(for: product)) { point in
                    LineMark(x: .value(String(localized: "日期"), point.date), y: .value(String(localized: "标价"), point.price), series: .value(String(localized: "商品"), product.id))
                        .foregroundStyle(color(index))
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: index == 0 ? [] : [6, 3]))
                        .interpolationMethod(.stepEnd)
                    PointMark(x: .value(String(localized: "日期"), point.date), y: .value(String(localized: "标价"), point.price))
                        .foregroundStyle(color(index)).symbol(index == 0 ? .circle : .diamond).symbolSize(24)
                }
            }
            if let selectedDate {
                RuleMark(x: .value(String(localized: "查看日期"), selectedDate)).foregroundStyle(.secondary.opacity(0.35))
            }
        }
        .chartYScale(domain: domain)
        .chartXScale(range: .plotDimension(padding: 16))
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.month().day())
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.12))
                AxisValueLabel {
                    if let price = value.as(Double.self) { Text("¥" + price.formatted(.number.precision(.fractionLength(0...1)))) }
                }
            }
        }
        .chartXSelection(value: $selectedDate)
        .frame(height: chartHeight)
        .padding(.top, 8).padding(.trailing, 8)
    }
}
