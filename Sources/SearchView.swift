import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: LibraryStore

    private var query: String {
        store.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                filters
                results
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 30)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("“\(query)”")
                    .font(.system(size: 22, weight: .semibold))
                    .lineLimit(2)
                    .truncationMode(.tail)
                Text("共 \(store.searchTotalCount.formatted()) 项")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
                Spacer(minLength: 8)
                Button("清除搜索") {
                    store.clearSearch()
                }
                .font(.system(size: 12))
                .buttonStyle(.link)
            }
            if store.searchTotalCount > store.searchResults.count {
                Text("结果较多，仅显示前 \(store.searchResults.count.formatted()) 项。继续输入可缩小范围。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
            }
        }
    }

    private var filters: some View {
        Picker("筛选", selection: $store.searchFilter) {
            ForEach(SearchFilter.allCases) { filter in
                Text(filter.label).tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 360)
        .controlSize(.small)
    }

    @ViewBuilder
    private var results: some View {
        if query.isEmpty {
            EmptyStateView(
                symbol: "magnifyingglass",
                title: "输入关键词",
                message: "可以搜索名称、扩展名、路径和分类说明。"
            )
            .frame(minHeight: 280)
        } else if store.searchResults.isEmpty {
            EmptyStateView(
                symbol: "magnifyingglass",
                title: "没有匹配项",
                message: "换一个更短的关键词，或把筛选改为“全部”。"
            )
            .frame(minHeight: 280)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(LocationID.allCases) { location in
                    let items = store.searchResults.filter { $0.location == location }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            SectionLabel(title: location.label, count: items.count)
                            ForEach(items) { item in
                                SearchResultRow(item: item)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct SearchResultRow: View {
    @EnvironmentObject private var store: LibraryStore
    let item: IndexItem
    @State private var hovering = false

    private var selected: Bool { store.selectedID == item.id }

    private var title: String {
        if item.isFolderLike && (item.parentID == item.location.rootID || item.isRoot) {
            return Curation.shared.meta(for: item).title
        }
        return item.name
    }

    private var symbol: String {
        if item.isFolderLike { return Curation.shared.meta(for: item).symbol }
        return item.kind.symbol
    }

    private var color: Color {
        if item.isFolderLike { return Curation.shared.meta(for: item).palette.color }
        return item.kind.palette.color
    }

    private var details: String {
        var parts: [String] = []
        if item.isFolderLike {
            parts.append(item.isCondensed ? "已收起的文件夹" : "文件夹")
        } else {
            parts.append(item.kind.label)
        }
        parts.append(item.parentPathLine)
        if !item.isDirectory, item.sizeBytes > 0 {
            parts.append(Fmt.bytes(item.sizeBytes))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Button {
            if item.canBrowse {
                store.openFolder(item)
                store.clearSearch()
            } else {
                store.selectItem(item)
            }
        } label: {
            HStack(alignment: .center, spacing: 8) {
                RowIcon(symbol: symbol, color: color, size: 15)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(details)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 10)
                if item.canBrowse {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.secondary.opacity(0.65))
                } else {
                    Image(systemName: "eye")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary.opacity(0.75))
                        .help("用 Quick Look 预览")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.16) : (hovering ? Color.primary.opacity(0.04) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            if item.canBrowse {
                Button("打开文件夹") {
                    store.openFolder(item)
                    store.clearSearch()
                }
            } else {
                Button("打开") { store.openExternal(item) }
                Button("用 Quick Look 预览") {
                    store.clearSearch()
                    store.selectItem(item)
                    QuickLookPreviewController.shared.showSelected()
                }
            }
            if store.canModify(item) {
                Divider()
                Button("移动至…") { store.requestMove(item) }
                Button("删除…", role: .destructive) { store.requestDelete(item) }
            }
            Button("在访达中显示") { store.revealInFinder(item) }
            Divider()
            Button("拷贝路径") { store.copyPath(item) }
        }
        .accessibilityLabel(item.canBrowse ? "打开文件夹 \(title)" : "预览 \(title)")
    }
}
