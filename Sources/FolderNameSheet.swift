import SwiftUI
import AppKit

struct FolderNameSheet: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let prompt: FolderNamePrompt
    @State private var name: String
    @State private var errorMessage: String?
    @FocusState private var nameFocused: Bool

    init(prompt: FolderNamePrompt) {
        self.prompt = prompt
        _name = State(initialValue: prompt.initialName)
    }

    private var isRename: Bool {
        if case .rename = prompt.mode { return true }
        return false
    }

    private var title: String {
        isRename ? "重命名文件夹" : "新建文件夹"
    }

    private var confirmTitle: String {
        isRename ? "重命名" : "创建"
    }

    private var detail: String {
        switch prompt.mode {
        case .create(let parentID):
            guard let parent = store.nodes[parentID] else { return "这个位置已不存在。" }
            let label = parent.isRoot ? parent.location.label : Curation.shared.meta(for: parent).title
            return "在“\(label)”里直接创建一个实际文件夹。"
        case .rename(let itemID):
            guard let item = store.nodes[itemID] else { return "这个文件夹已不存在。" }
            return "直接修改磁盘上的文件夹“\(item.name)”。"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("文件夹名称", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($nameFocused)
                .onSubmit(commit)
                .onChange(of: name) { _, _ in
                    if errorMessage != nil { errorMessage = nil }
                }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button("取消") {
                    store.namePrompt = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button(confirmTitle, action: commit)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear {
            DispatchQueue.main.async {
                nameFocused = true
            }
        }
    }

    private func commit() {
        if let issue = store.submitNamePrompt(name) {
            errorMessage = issue
            nameFocused = true
        } else {
            errorMessage = nil
            dismiss()
        }
    }
}
