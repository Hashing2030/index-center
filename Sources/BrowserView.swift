import SwiftUI

struct BrowserView: View {
    @EnvironmentObject private var store: LibraryStore

    private var selectedChild: IndexItem? {
        guard let folder = store.currentFolder, let selected = store.selectedItem else { return nil }
        return store.children(of: folder.id).contains(where: { $0.id == selected.id }) ? selected : nil
    }

    var body: some View {
        Group {
            if let folder = store.currentFolder {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        breadcrumbBar
                        header(folder)
                        actionBar(folder)
                        if folder.isCondensed {
                            condensedNotice(folder)
                        } else if folder.isRoot {
                            rootContent(folder)
                        } else {
                            folderContent(folder)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 18)
                    .padding(.bottom, 30)
                    .frame(maxWidth: 1000, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            } else {
                EmptyStateView(
                    symbol: "folder",
                    title: "选择一个位置",
                    message: "从左侧的“下载”“桌面”或“文稿”开始浏览。"
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Breadcrumb, drop targets, undo

    private var breadcrumbBar: some View {
        let crumbs = store.breadcrumbNodes()
        return HStack(spacing: 3) {
            if store.path.count > 1 {
                Button {
                    store.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("返回上一级")
                .accessibilityLabel("返回上一级")
                .padding(.trailing, 2)
            }

            ForEach(Array(crumbs.enumerated()), id: \.element.id) { index, node in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Color.secondary.opacity(0.65))
                }
                BreadcrumbCrumb(
                    node: node,
                    title: breadcrumbTitle(node),
                    isCurrent: index == crumbs.count - 1
                )
            }

            Spacer(minLength: 8)

            if let undo = store.lastMoveUndo {
                Button {
                    store.undoLastMove()
                } label: {
                    Label("撤销移动", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.borderless)
                .help("将“\(undo.itemName)”移回原位置")
                .accessibilityLabel("撤销移动 \(undo.itemName)")
            }

            if let folder = store.currentFolder, !folder.isCondensed {
                Menu {
                    ForEach(SortOption.allCases) { option in
                        Button(store.sort == option ? "✓ \(option.label)" : option.label) {
                            store.sort = option
                        }
                    }
                } label: {
                    Label("排序：\(store.sort.label)", systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("选择排序方式")
            }
        }
        .frame(minHeight: 26)
    }

    private func breadcrumbTitle(_ node: IndexItem) -> String {
        if node.isRoot { return node.location.label }
        if node.parentID == node.location.rootID { return Curation.shared.meta(for: node).title }
        return node.name
    }

    // MARK: - Header

    private func header(_ folder: IndexItem) -> some View {
        let meta = Curation.shared.meta(for: folder)
        let title = folder.isRoot ? folder.location.label : meta.title
        let subtitle = store.summary(for: folder)
        let summary: String = {
            if folder.isCondensed { return "已收起" }
            return "\(folder.fileCount.formatted()) 项 · \(Fmt.bytes(folder.sizeBytes))"
        }()

        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.system(size: 22, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Folder and item actions

    private func actionBar(_ folder: IndexItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    store.revealInFinder(folder)
                } label: {
                    Label("在访达中显示", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.copyPath(folder)
                } label: {
                    Label("拷贝路径", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer(minLength: 0)

                Button {
                    store.requestNewFolder(in: folder)
                } label: {
                    Label("新建文件夹", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!store.canCreateFolder(in: folder))
                .help(store.canCreateFolder(in: folder)
                    ? "在当前文件夹中新建一个实际文件夹"
                    : "原位保留目录，不能新建文件夹")
            }

            if let selected = selectedChild {
                let editable = store.canModify(selected)
                HStack(spacing: 8) {
                    Label("已选择：\(selected.name)", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)

                    if selected.isFolderLike {
                        let renameAllowed = store.canRenameFolder(selected)
                        Button {
                            store.requestRenameFolder(selected)
                        } label: {
                            Label("重命名…", systemImage: "pencil")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!renameAllowed)
                        .help(renameAllowed ? "直接重命名磁盘上的文件夹" : "原位保留目录，不能重命名")
                    }

                    Button {
                        store.requestMove(selected)
                    } label: {
                        Label("移动至…", systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!editable)
                    .help(editable ? "移动“\(selected.name)”到其他文件夹" : "原位保留目录，不能移动或删除")

                    Button(role: .destructive) {
                        store.requestDelete(selected)
                    } label: {
                        Label("删除…", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!editable)
                    .help(editable ? "把“\(selected.name)”移到废纸篓" : "原位保留目录，不能移动或删除")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.accentColor.opacity(0.08))
                )
            }
        }
    }

    // MARK: - Contents

    @ViewBuilder
    private func rootContent(_ folder: IndexItem) -> some View {
        let folders = store.topLevelFolders(for: folder.location)
        let files = store.rootLevelFiles(for: folder.location)

        if !folders.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel(title: "分类", count: folders.count)
                ForEach(folders) { item in
                    CategoryRow(item: item)
                }
            }
        }

        if !files.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel(title: "根目录文件", count: files.count)
                ForEach(files) { item in
                    FileRow(item: item)
                }
            }
        }

        if folders.isEmpty && files.isEmpty {
            EmptyStateView(
                symbol: "folder",
                title: "这个位置是空的",
                message: "没有可显示的文件或文件夹。"
            )
            .frame(minHeight: 220)
        }
    }

    @ViewBuilder
    private func folderContent(_ folder: IndexItem) -> some View {
        let folders = store.childFolders(of: folder.id)
        let files = store.childFiles(of: folder.id)

        if !folders.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel(title: "文件夹", count: folders.count)
                ForEach(folders) { item in
                    CategoryRow(item: item, showChevron: true, showsBlurb: false)
                }
            }
        }

        if !files.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel(title: "文件", count: files.count)
                ForEach(files) { item in
                    FileRow(item: item)
                }
            }
        }

        if folders.isEmpty && files.isEmpty {
            EmptyStateView(
                symbol: "folder",
                title: "这个文件夹是空的",
                message: "没有可显示的文件。"
            )
            .frame(minHeight: 220)
        }
    }

    private func condensedNotice(_ folder: IndexItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(store.summary(for: folder))
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
            Text("此目录保持原位，并已从索引中收起内部条目。可在访达中打开。")
                .font(.system(size: 12))
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("在访达中显示") {
                store.revealInFinder(folder)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}

private struct BreadcrumbCrumb: View {
    @EnvironmentObject private var store: LibraryStore
    let node: IndexItem
    let title: String
    let isCurrent: Bool
    @State private var isTargeted = false

    var body: some View {
        Group {
            if isCurrent {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.primary)
            } else {
                Button(title) {
                    store.openFolder(node)
                }
                .font(.system(size: 11.5))
                .buttonStyle(.link)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.18) : Color.clear)
        )
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { ids, _ in
            store.moveDropped(ids: ids, to: node)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
        .help(node.canBrowse ? "拖到这里可移入“\(title)”" : title)
    }
}
