import SwiftUI
import AppKit

extension IndexItem {
    var parentPathLine: String {
        let parent = (relPath as NSString).deletingLastPathComponent
        if parent.isEmpty { return location.label }
        return "\(location.label) / \(parent.replacingOccurrences(of: "/", with: " / "))"
    }

    var sizeLine: String {
        if isDirectory || sizeBytes == 0 { return "—" }
        return Fmt.bytes(sizeBytes)
    }
}

struct RowIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .regular))
            .foregroundStyle(color)
            .symbolRenderingMode(.monochrome)
            .frame(width: 24)
            .accessibilityHidden(true)
    }
}

struct SectionLabel: View {
    let title: String
    var count: Int? = nil
    var trailing: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.secondary)
            if let count {
                Text("\(count.formatted())")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Color.secondary.opacity(0.75))
            }
            Spacer(minLength: 8)
            if let trailing, let action {
                Button(trailing, action: action)
                    .font(.system(size: 12))
                    .buttonStyle(.link)
            } else if let trailing {
                Text(trailing)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(Color.secondary.opacity(0.75))
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 300)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

extension View {
    @ViewBuilder
    func indexItemDrag(enabled: Bool, id: String) -> some View {
        if enabled {
            self.onDrag {
                NSItemProvider(object: id as NSString)
            }
        } else {
            self
        }
    }
}

struct CategoryRow: View {
    @EnvironmentObject private var store: LibraryStore
    let item: IndexItem
    var showChevron: Bool = true
    var showsBlurb: Bool = true
    var singleClickOpens: Bool = false
    @State private var hovering = false
    @State private var dropTargeted = false

    private var meta: CategoryMeta { Curation.shared.meta(for: item) }
    private var isSelected: Bool { store.selectedID == item.id }

    private var rowBackground: Color {
        if dropTargeted {
            return Color.accentColor.opacity(0.22)
        }
        if !singleClickOpens && isSelected {
            return Color.accentColor.opacity(0.16)
        }
        return hovering ? Color.primary.opacity(0.04) : Color.clear
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                if singleClickOpens {
                    store.activate(item)
                } else {
                    store.selectItem(item)
                }
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    RowIcon(symbol: meta.symbol, color: meta.palette.color, size: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(meta.title)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if meta.badge == "待归类" {
                                Text("待归类")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color.orange)
                            }
                            if item.isCondensed {
                                Text("已收起")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                        if showsBlurb {
                            Text(store.summary(for: item))
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(item.isCondensed ? "—" : "\(item.fileCount.formatted()) 项")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
                .padding(.leading, 10)
                .padding(.trailing, showChevron ? 2 : 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    if !singleClickOpens {
                        store.activate(item)
                    }
                }
            )
            .accessibilityLabel(
                singleClickOpens
                ? (item.canBrowse ? "打开 \(meta.title)" : "查看已收起的 \(meta.title)")
                : "选择 \(meta.title)"
            )

            if showChevron {
                if item.canBrowse {
                    Button {
                        store.openFolder(item)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.secondary.opacity(0.65))
                            .frame(width: 30, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("打开文件夹")
                    .accessibilityLabel("打开 \(meta.title)")
                } else {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.secondary.opacity(0.65))
                        .frame(width: 30, height: 44)
                        .help(meta.badge ?? "已收起")
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(rowBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(dropTargeted ? Color.accentColor.opacity(0.75) : Color.clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .indexItemDrag(enabled: store.canModify(item), id: item.id)
        .dropDestination(for: String.self) { ids, _ in
            guard item.canBrowse, !item.isProtected else { return false }
            return store.moveDropped(ids: ids, to: item)
        } isTargeted: { targeted in
            dropTargeted = targeted && item.canBrowse && !item.isProtected
        }
        .contextMenu {
            if item.canBrowse {
                Button("打开") { store.openFolder(item) }
            }
            if store.canCreateFolder(in: item) {
                Button("新建文件夹…") { store.requestNewFolder(in: item) }
            }
            if store.canModify(item) {
                if store.canRenameFolder(item) {
                    Button("重命名…") { store.requestRenameFolder(item) }
                }
                Button("移动至…") { store.requestMove(item) }
                Button("删除…", role: .destructive) { store.requestDelete(item) }
                Divider()
            }
            Button("在访达中显示") { store.revealInFinder(item) }
            Divider()
            Button("拷贝路径") { store.copyPath(item) }
        }
    }
}

struct FileRow: View {
    @EnvironmentObject private var store: LibraryStore
    let item: IndexItem
    var showsLocation: Bool = false
    @State private var hovering = false

    private var selected: Bool { store.selectedID == item.id }

    var body: some View {
        Button {
            store.selectItem(item)
        } label: {
            HStack(alignment: .center, spacing: 8) {
                RowIcon(symbol: item.kind.symbol, color: item.kind.palette.color, size: 15)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.system(size: 13.5))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if showsLocation {
                        Text(item.parentPathLine)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 10)
                if showsLocation {
                    Text(item.kind.label)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                    Text(item.sizeLine)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 70, alignment: .trailing)
                } else {
                    Text(item.sizeLine)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 72, alignment: .trailing)
                    Text(Fmt.modified(item.modified))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                        .frame(width: 92, alignment: .trailing)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.16) : (hovering ? Color.primary.opacity(0.04) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .indexItemDrag(enabled: store.canModify(item), id: item.id)
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                store.openExternal(item)
            }
        )
        .contextMenu {
            Button("打开") { store.openExternal(item) }
            Button("显示预览") { store.selectItem(item) }
            if store.canModify(item) {
                Divider()
                Button("移动至…") { store.requestMove(item) }
                Button("删除…", role: .destructive) { store.requestDelete(item) }
            }
            Divider()
            Button("在访达中显示") { store.revealInFinder(item) }
            Button("拷贝路径") { store.copyPath(item) }
        }
        .accessibilityLabel("预览 \(item.name)")
    }
}
