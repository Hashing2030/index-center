import SwiftUI

struct ContentSearchView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var content: ContentIndexStore
    @Environment(\.dismiss) private var dismiss

    @State private var keyInput = ""
    @State private var keyMessage: String?

    private var trimmedKey: String {
        keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("文档内容搜索")
                        .font(.system(size: 19, weight: .semibold))
                    Text("用一句话描述大概内容，借助 OhMyGPT 文本向量查找文档。")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.secondary)
                }
                Spacer(minLength: 12)
                Button("完成") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            setupSection
            Divider()
            searchBar
            resultsSection
        }
        .padding(20)
        .frame(minWidth: 680, idealWidth: 720, minHeight: 560, idealHeight: 640)
    }

    @ViewBuilder
    private var setupSection: some View {
        if !content.hasKey {
            VStack(alignment: .leading, spacing: 7) {
                Text("连接 OhMyGPT")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("API Key 只保存在这台 Mac 的钥匙串。只对截图和文字图片用本机 Vision OCR 识别；带相机信息的照片和 L#### 相机照片会跳过。只把文字用于向量，不上传图片本身，也不做图片描述。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    SecureField("粘贴 OhMyGPT API Key", text: $keyInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(saveKey)
                    Button("保存 Key", action: saveKey)
                        .buttonStyle(.borderedProminent)
                        .disabled(trimmedKey.isEmpty)
                }
                if let keyMessage {
                    Text(keyMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.red)
                }
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
        } else {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.green)
                    Text("Key 已保存 · \(ContentIndexStore.model)")
                        .font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 8)
                    Toggle("自动增量", isOn: $content.autoUpdate)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .help("开启后，应用启动和文件变化时会自动处理新增或内容变化的文档")
                    Button(indexButtonTitle) {
                        content.startUpdate()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(content.isIndexing)
                }

                if content.isIndexing {
                    ProgressView(
                        value: Double(content.processedFiles),
                        total: Double(max(content.totalFiles, 1))
                    )
                    .controlSize(.small)
                    Text(indexProgressLine)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.secondary)
                } else {
                    Text(indexStatusLine)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.secondary)
                }

                if let error = content.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("索引文档正文（Markdown、TXT、PDF 文本层、Word 等）和图片文字（本机 Vision OCR，原图不上传）。带相机 EXIF/TIFF 信息或 L#### 命名的照片自动跳过；扫描版 PDF 暂不做 OCR。首次建立索引后，只处理新增或内容变化的文件；重命名、移动、打开或预览不会重新请求云端。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.secondary.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
        }
    }

    private var indexButtonTitle: String {
        if content.isIndexing { return "索引中…" }
        return content.documentCount == 0 ? "建立内容索引" : "更新内容索引"
    }

    private var indexStatusLine: String {
        guard content.documentCount > 0 else {
            return "尚未建立内容索引。"
        }
        let date = content.lastIndexedAt.map { Fmt.modified($0) } ?? "—"
        let empty = content.emptyFiles > 0 ? " · \(content.emptyFiles.formatted()) 个无可索引文字" : ""
        return "已索引 \(content.documentCount.formatted()) 份文件 · \(content.chunkCount.formatted()) 段\(empty) · 上次 \(date)"
    }

    private var indexProgressLine: String {
        let current = content.currentFileName.map { " · \($0)" } ?? ""
        return "正在处理 \(content.processedFiles)/\(content.totalFiles) 份文档 · 新增 \(content.newFiles) · 修改 \(content.changedFiles) · 未变 \(content.unchangedFiles)\(current)"
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            TextField("描述你想找的内容，例如：去年总结里讲成本控制的那段", text: $content.searchQuery)
                .textFieldStyle(.roundedBorder)
                .onSubmit { content.search() }
            Button {
                content.search()
            } label: {
                Label("搜索", systemImage: "magnifyingglass")
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                content.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || content.isSearching
                    || !content.hasKey
                    || content.documentCount == 0
            )
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        if content.isSearching {
            VStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在用向量匹配文档…")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        } else if let error = content.searchError {
            Label(error, systemImage: "exclamationmark.triangle")
                .font(.system(size: 12))
                .foregroundStyle(Color.orange)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
        } else if content.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text("搜索会同时看正文和段落语义，不只是文件名。")
                    .font(.system(size: 12.5))
                Text("点击结果会回到主窗口并定位到该文件，再按空格即可用 Quick Look 预览。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
        } else if content.searchResults.isEmpty {
            EmptyStateView(
                symbol: "doc.text.magnifyingglass",
                title: "没有找到匹配的文档",
                message: "可以换一种更短或更口语化的说法，或先确认文档已加入内容索引。"
            )
            .frame(minHeight: 200)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                Text("找到 \(content.searchResults.count.formatted()) 个相关文件 · 按相似度排序")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.secondary)
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(content.searchResults) { hit in
                            ContentSearchResultRow(hit: hit) {
                                open(hit)
                            }
                        }
                    }
                }
            }
        }
    }

    private func saveKey() {
        guard !trimmedKey.isEmpty else { return }
        if content.saveAPIKey(trimmedKey) {
            keyInput = ""
            keyMessage = nil
        } else {
            keyMessage = "写入本机钥匙串失败，请重试。"
        }
    }

    private func open(_ hit: ContentSearchHit) {
        guard let item = store.nodes[hit.fileID] else { return }
        store.revealInApp(item)
        dismiss()
    }
}

private struct ContentSearchResultRow: View {
    @EnvironmentObject private var store: LibraryStore
    let hit: ContentSearchHit
    let open: () -> Void
    @State private var hovering = false

    private var item: IndexItem? { store.nodes[hit.fileID] }

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "doc.text")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.accentColor)
                    .symbolRenderingMode(.monochrome)
                    .frame(width: 24)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item?.name ?? hit.fileID)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let path = item?.breadcrumb {
                        Text(path)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.secondary.opacity(0.8))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Text(hit.snippet)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    Text(String(format: "相近度 %.2f", hit.score))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color.secondary.opacity(0.75))
                }
                Spacer(minLength: 8)
                Image(systemName: "scope")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary.opacity(0.65))
                    .help("在主窗口定位")
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.05) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
