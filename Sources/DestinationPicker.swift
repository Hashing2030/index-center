import SwiftUI

struct DestinationPickerView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let item: IndexItem
    @State private var targetID: String

    init(item: IndexItem) {
        self.item = item
        _targetID = State(initialValue: item.parentID ?? item.location.rootID)
    }

    private var targetFolder: IndexItem? { store.nodes[targetID] }

    private var locationSelection: Binding<LocationID> {
        Binding(
            get: { targetFolder?.location ?? item.location },
            set: { targetID = $0.rootID }
        )
    }

    private var validationReason: String? {
        guard let targetFolder else { return "目标文件夹不存在。" }
        return store.moveValidation(item: item, to: targetFolder)
    }

    private var path: [IndexItem] {
        store.pathNodes(to: targetID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("移动“\(item.name)”")
                .font(.system(size: 18, weight: .semibold))
                .lineLimit(2)
                .truncationMode(.middle)
            Text("选择要放置到的文件夹。不会覆盖同名项目；移动后可以在顶部栏撤销。")
                .font(.system(size: 12))
                .foregroundStyle(Color.secondary)

            Picker("位置", selection: locationSelection) {
                ForEach(LocationID.allCases) { location in
                    Text(location.label).tag(location)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 260)

            pathBar

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let folders = store.destinationFolders(in: targetID, for: item)
                    if folders.isEmpty {
                        Text("没有可进入的子文件夹，可以直接移动到这里。")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ForEach(folders) { folder in
                            DestinationFolderRow(folder: folder) {
                                targetID = folder.id
                            }
                        }
                    }
                }
                .padding(4)
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let validationReason {
                Label(validationReason, systemImage: "exclamationmark.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button("移动到这里") {
                    guard let targetFolder, store.performMove(item, to: targetFolder) else { return }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(validationReason != nil)
            }
        }
        .padding(18)
        .frame(minWidth: 540, idealWidth: 560, minHeight: 420, idealHeight: 460)
    }

    private var pathBar: some View {
        HStack(spacing: 3) {
            ForEach(Array(path.enumerated()), id: \.element.id) { index, node in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Color.secondary.opacity(0.65))
                }
                if index == path.count - 1 {
                    Text(Curation.shared.meta(for: node).title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                } else {
                    Button(Curation.shared.meta(for: node).title) {
                        targetID = node.id
                    }
                    .font(.system(size: 12))
                    .buttonStyle(.link)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Text("移动到这里的目的地：\(targetFolder.map { Curation.shared.meta(for: $0).title } ?? "—")")
                .font(.system(size: 11))
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
        }
        .frame(minHeight: 24)
    }
}

private struct DestinationFolderRow: View {
    let folder: IndexItem
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Color.accentColor)
                    .symbolRenderingMode(.monochrome)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Curation.shared.meta(for: folder).title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(folder.isProtected ? "原位保留 · 不可放入" : "\(folder.fileCount.formatted()) 项")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.secondary.opacity(0.6))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.05) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
