//
//  ToolDrawer.swift
//  CampuraOne
//
//  Created by Lin Shay on 16/06/2026.
//

import SwiftUI
import PetaToolKit
import PetaKitUIX
import SwiftData

#Preview("app - 已登录") {
    PreviewAppView()
}

// MARK: - 常驻工具的数据结构

/// 工具箱里一直存在的按钮。
///
/// 这里不再保存 AnyView。
/// AnyView 虽然方便，但会抹掉真实 View 类型，而且容易把导航逻辑塞进数据模型。
/// 现在改成保存 action，点击后由外层页面决定打开什么界面。
struct ToolsItem: Identifiable {
    enum Kind: String, Identifiable {
        case shoppingBag
        case lastPurchase
        case randomRecommendation
        case safetyCheckIn
        
        var id: String { rawValue }
    }
    
    let kind: Kind
    let name: String
    let description: String
    let icon: String
    let action: () -> Void
    
    var id: Kind { kind }
}

// MARK: - 工具抽屉

struct ToolDrawer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var contentHeight: CGFloat = 0
    @State private var isRevealed = false
    @State private var isClosing = false
    let sourceBounds: CGRect
    let containerSize: CGSize
    let topInset: CGFloat
    /// 最近没有浏览商品或促销时，传 nil 即可。
    /// nil 时，“你刚看过”整张卡片都不会出现。
    let recentlyViewed: RecentlyViewedItem?
    
    /// 这些闭包由外层页面传入。
    /// ToolDrawer 只负责显示，不负责决定具体的导航方式。
    let onOpenShoppingBag: () -> Void
    let onOpenLastPurchase: () -> Void
    let onOpenRandomRecommendation: () -> Void
    let onOpenProduct: (Product) -> Void
    let onOpenSale: (SaleEvent) -> Void
    
    @Binding var isExpand: Bool
    
    init(
        isExpand: Binding<Bool>,
        sourceBounds: CGRect,
        containerSize: CGSize,
        topInset: CGFloat = 0,
        recentlyViewed: RecentlyViewedItem? = nil,
        onOpenShoppingBag: @escaping () -> Void = {},
        onOpenLastPurchase: @escaping () -> Void = {},
        onOpenRandomRecommendation: @escaping () -> Void = {},
        onOpenProduct: @escaping (Product) -> Void = { _ in },
        onOpenSale: @escaping (SaleEvent) -> Void = { _ in }
    ) {
        self._isExpand = isExpand
        self.sourceBounds = sourceBounds
        self.containerSize = containerSize
        self.topInset = topInset
        self.recentlyViewed = recentlyViewed
        self.onOpenShoppingBag = onOpenShoppingBag
        self.onOpenLastPurchase = onOpenLastPurchase
        self.onOpenRandomRecommendation = onOpenRandomRecommendation
        self.onOpenProduct = onOpenProduct
        self.onOpenSale = onOpenSale
    }
    
    /// 常驻按钮统一在这里生成。
    /// 以后想增加新工具，只需要：
    /// 1. 在 Kind 里增加一个 case
    /// 2. 在这个数组里增加一个 ToolsItem
    private var persistentItems: [ToolsItem] {
        [
            ToolsItem(
                kind: .randomRecommendation,
                name: String(localized: "智能推荐"),
                description: String(localized: "不知道吃什么?根据你的课表信息推断你的可分配时间,为你推荐最合适的饮食"),
                icon: "sparkles",
                action: onOpenRandomRecommendation
            ),
            ToolsItem(
                kind: .lastPurchase,
                name: String(localized: "上次购买"),
                description: String(localized: "快速回到最近订单"),
                icon: "clock.arrow.circlepath",
                action: onOpenLastPurchase
            ),
            ToolsItem(
                kind: .shoppingBag,
                name: String(localized: "购物车"),
                description: String(localized: "查看已加入的商品"),
                icon: "cart.fill",
                action: onOpenShoppingBag
            ),
            ToolsItem(
                kind: .safetyCheckIn,
                name: String(localized: "平安确认"),
                description: String(localized: "给信任的人发送平安路线与实时路线进程"),
                icon: "checkmark.shield",
                action: {}
            )
        ]
    }
    
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black.opacity(.colorScheme(light: 0.09, dark: 0.20, colorScheme))
                .ignoresSafeArea()
                .opacity(isRevealed ? 1 : 0)
                .contentShape(Rectangle())
                .onTapGesture { dismiss() }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("实用工具")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 12)
                            .accessibilityAddTraits(.isHeader)
                            .opacity(isRevealed ? 1 : 0)
                            .animation(.easeInOut(duration: 0.18), value: isRevealed)

                        if let recentlyViewed {
                            recentlyViewedCard(recentlyViewed)
                                .modifier(ToolDrawerArrival(isRevealed: isRevealed, index: persistentItems.count, lastIndex: persistentItems.count))
                        }

                        ForEachWithIndex(persistentItems) { index, item in
                            toolButton(item)
                                .modifier(ToolDrawerArrival(isRevealed: isRevealed, index: persistentItems.count - index - 1, lastIndex: persistentItems.count))
                        }
                    }
                    .padding(.vertical, 4)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .scrollClipDisabled()
                .allowsHitTesting(isRevealed && !isClosing)
                .frame(height: min(contentHeight, maximumContentHeight))
                .background {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .overlay {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .foregroundColorScheme(light: .white, dark: .black)
                                .opacity(.colorScheme(light: 0.34, dark: 0.28, colorScheme))
                        }
                        .blur(radius: 8)
                        .opacity(isRevealed ? 0.85 : 0)
                        .animation(.easeOut(duration: 0.25), value: isRevealed)
                }

                ToolDrawerButton(isExpand: $isExpand, onToggle: { dismiss() })
            }
            .frame(width: panelWidth, alignment: .leading)
            .padding(.leading, sourceBounds.minX)
            .padding(.bottom, max(0, containerSize.height - sourceBounds.maxY))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .accessibilityAction(.escape) { dismiss() }
        .onChange(of: contentHeight) { _, height in
            if height > 0, !isClosing {
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.24)) {
                    isRevealed = true
                }
            }
        }
    }

    private var panelWidth: CGFloat {
        min(280, max(0, containerSize.width - sourceBounds.minX * 2) * 0.76)
    }

    private var maximumContentHeight: CGFloat {
        max(1, sourceBounds.minY - topInset - 16)
    }

    private func dismiss(afterClosing: @escaping () -> Void = {}) {
        guard !isClosing else { return }
        isClosing = true
        withAnimation(reduceMotion ? .easeOut(duration: 0.1) : .easeInOut(duration: 0.22)) {
            isRevealed = false
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.12 : 0.34))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                isExpand = false
            }
            afterClosing()
        }
    }
    
    // MARK: 你刚看过
    
    private func recentlyViewedCard(_ item: RecentlyViewedItem) -> some View {
        ToolDrawerCard(title: item.title, description: String(localized: "你刚看过 · \(String(describing: item.description))"), icon: item.icon)
            .beButton {
                dismiss { openRecentlyViewed(item) }
            }
            .buttonStyle(.plain)
    }
    
    /// 根据最近浏览内容的实际类型，调用正确的外部闭包。
    private func openRecentlyViewed(
        _ item: RecentlyViewedItem
    ) {
        switch item {
        case .product(let product):
            onOpenProduct(product)
        case .sale(let sale):
            onOpenSale(sale)
        }
    }
    
    // MARK: 常驻工具按钮
    
    private func toolButton(_ item: ToolsItem) -> some View {
        ToolDrawerCard(title: item.name, description: item.description, icon: item.icon)
            .beButton {
                dismiss(afterClosing: item.action)
            }
            .buttonStyle(.plain)
    }
}

struct ToolDrawerAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct ToolDrawerButton: View {
    @Binding var isExpand: Bool
    var onToggle: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = 50

    var body: some View {
        Image(systemName: isExpand ? "xmark" : "list.bullet")
            .font(.title3.weight(.semibold))
            .foregroundStyle(.primary)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: diameter, height: diameter)
            .background(.regularMaterial, in: Circle())
            .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 4)
            .beButton {
                if let onToggle {
                    onToggle()
                } else {
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.3)) {
                        isExpand.toggle()
                    }
                }
                Haptics.play(.soft)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpand ? String(localized: "收起实用工具") : String(localized: "展开实用工具"))
            .accessibilityValue(isExpand ? String(localized: "已展开") : String(localized: "已收起"))
    }
}

private struct ToolDrawerCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let description: String
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(description)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .shadow(color: .black.opacity(.colorScheme(light: 0.15, dark: 0.4, colorScheme)), radius: 2, x: 0, y: 1)

            Spacer(minLength: 4)
            Image(systemName: "arrow.up.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(description)
    }
}

private struct ToolDrawerArrival: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isRevealed: Bool
    let index: Int
    let lastIndex: Int

    func body(content: Content) -> some View {
        content
            .opacity(isRevealed ? 1 : 0)
            .offset(y: reduceMotion || isRevealed ? 0 : 12)
            .scaleEffect(reduceMotion || isRevealed ? 1 : 0.94, anchor: .bottomLeading)
            .animation(
                reduceMotion ? .easeOut(duration: 0.12) :
                    (isRevealed
                        ? Animation.spring(response: 0.32, dampingFraction: 0.88)
                        : Animation.easeIn(duration: 0.18))
                    .delay(Double(isRevealed ? index : lastIndex - index) * 0.025),
                value: isRevealed
            )
    }
}
