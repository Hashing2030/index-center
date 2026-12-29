import SwiftUI

struct InspectorView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        Group {
            if let item = store.selectedItem {
                ItemInspector(item: item)
                    .id(item.id)
            } else {
                InspectorIdleView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 300, idealWidth: 380, maxWidth: 520)
    }
}

private struct ItemInspector: View {
    @EnvironmentObject private var store: LibraryStore
    let item: IndexItem

    private var meta: CategoryMeta { Curation.shared.meta(for: item) }
    private var displayTitle: String { item.isDirectory && !item.isPackage ? meta.title : item.name }
    private var displaySymbol: String { item.isDirectory && !item.isPackage ? meta.symbol : item.kind.symbol }
    private var displayColor: Color { item.isDirectory && !item.isPackage ? meta.palette.color : item.kind.palette.color }

    private var metaLine: String {
        if item.isDirectory && !item.isPackage {
            if item.isCondensed { return item.isProtected ? "原位保留 · 已收起" : "文件夹 · 已收起" }
            return "文件夹 · \(item.fileCount.formatted()) 项 · 修改于 \(Fmt.modified(item.modified))"
        }
        return "\(item.kind.label) · \(item.sizeLine) · 修改于 \(Fmt.modified(item.modified))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if item.isCondensed {
                condensedContent
            } else {
                actionButtons
                Text(metaLine)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                previewSection
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: displaySymbol)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(displayColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(displayTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(3)
                    .textSelection(.enabled)
                Text(item.breadcrumb)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 7) {
            Button {
                if item.canBrowse {
                    store.openFolder(item)
                } else {
                    store.openExternal(item)
                }
            } label: {
                Label(item.canBrowse ? "进入文件夹" : "打开", systemImage: item.canBrowse ? "folder" : "arrow.up.forward.app")
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                store.revealInFinder(item)
            } label: {
                Label("在访达中显示", systemImage: "folder")
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.small)
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("预览")
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary)
            ZStack {
                Color.previewBackground
                nativePreview
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 1)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: 200)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var nativePreview: some View {
        switch item.kind {
        case .markdown:
            MarkdownPreview(url: item.url, refreshToken: store.refreshToken)
        case .pdf:
            PDFKitPreview(url: item.url, refreshToken: store.refreshToken)
        case .image:
            ImagePreview(url: item.url, refreshToken: store.refreshToken)
        default:
            QuickLookPreview(url: item.url, refreshToken: store.refreshToken)
        }
    }

    private var condensedContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(metaLine)
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary)
            Text(store.summary(for: item))
                .font(.system(size: 12.5))
                .fixedSize(horizontal: false, vertical: true)
            Text("此目录保持原位，内部条目未展开。可在访达中打开。")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !store.children(of: item.id).isEmpty {
                Text("可预览")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary)
                    .padding(.top, 4)
                ForEach(store.children(of: item.id)) { child in
                    Button {
                        store.selectItem(child)
                    } label: {
                        HStack(spacing: 8) {
                            RowIcon(symbol: child.kind.symbol, color: child.kind.palette.color, size: 14)
                            Text(child.name)
                                .font(.system(size: 12.5))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Color.secondary.opacity(0.65))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                store.revealInFinder(item)
            } label: {
                Label("在访达中显示", systemImage: "folder")
                    .font(.system(size: 12))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 2)

            Text(item.url.path)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Color.secondary.opacity(0.8))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct InspectorIdleView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        VStack(spacing: 7) {
            Spacer()
            Image(systemName: "eye")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(Color.secondary.opacity(0.65))
            Text("选择文件以预览")
                .font(.system(size: 13))
                .foregroundStyle(Color.secondary)
            if let folder = store.currentFolder {
                let meta = Curation.shared.meta(for: folder)
                Text("\(folder.isRoot ? folder.location.label : meta.title) · \(folder.isCondensed ? "已收起" : "\(folder.fileCount.formatted()) 项")")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary.opacity(0.8))
                    .lineLimit(1)
            }
            Spacer()
            Text("只读 · 使用系统原生预览")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.secondary.opacity(0.7))
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
