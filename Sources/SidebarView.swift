import SwiftUI

enum SidebarItem: Hashable {
    case overview
    case location(LocationID)
}

struct SidebarView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("资料库")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 5)

            VStack(alignment: .leading, spacing: 1) {
                SidebarButton(
                    symbol: "house",
                    title: "总览",
                    trailing: nil,
                    warning: false,
                    isSelected: store.section == .overview,
                    action: { store.openOverview() }
                )
                .accessibilityLabel("总览")

                ForEach(LocationID.allCases) { location in
                    SidebarButton(
                        symbol: location.symbol,
                        title: location.label,
                        trailing: locationCountText(location),
                        warning: store.errors[location] != nil,
                        isSelected: isSelected(location),
                        action: { store.openLocation(location) }
                    )
                    .accessibilityLabel(locationAccessibilityLabel(location))
                }
            }
            .padding(.horizontal, 8)

            Spacer(minLength: 0)
            sidebarFooter
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 250)
    }

    private func isSelected(_ location: LocationID) -> Bool {
        if case .location(location) = store.section { return true }
        return false
    }

    private func locationCountText(_ location: LocationID) -> String {
        if store.errors[location] != nil { return "需授权" }
        return (store.roots[location]?.fileCount ?? 0).formatted()
    }

    private func locationAccessibilityLabel(_ location: LocationID) -> String {
        if store.errors[location] != nil { return "\(location.label)，无法读取" }
        return "\(location.label)，\(store.roots[location]?.fileCount ?? 0) 项"
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                Text(store.sidebarSpotlightLine)
                    .font(.system(size: 10.5))
                    .lineLimit(2)
            }
            .foregroundStyle(Color.secondary)
            Text("⌃⌥Space 显示/隐藏 · 空格预览")
                .font(.system(size: 10))
                .foregroundStyle(Color.secondary.opacity(0.8))
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SidebarButton: View {
    let symbol: String
    let title: String
    let trailing: String?
    let warning: Bool
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.gray)
                    .symbolRenderingMode(.monochrome)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 6)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(warning ? Color.orange : Color.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : (hovering ? Color.primary.opacity(0.04) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
