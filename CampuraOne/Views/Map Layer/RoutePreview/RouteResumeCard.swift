import SwiftUI
import PetaKitUIX

/// Visible while choosing a stop on the dashboard. The session stays in memory.
struct RouteResumeCard: View {
    @ObservedObject var route: RoutePreviewStore
    @ObservedObject private var navigation = StudentNavigationStore.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                .font(.title3).foregroundStyle(Color.accentColor)
                .frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("继续查看路线").font(.subheadline.weight(.semibold))
                Text(navigation.plan?.destination?.name ?? route.target?.title ?? String(localized: "校园路线"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.up").font(.subheadline.weight(.semibold)).accessibilityHidden(true)
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.accentColor.opacity(0.2)))
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .beButton(route.resume).buttonStyle(.plain)
        .accessibilityIdentifier("route.resume")
    }
}
