import Foundation

enum ContentSummary {
    static func make(
        for item: IndexItem,
        nodes: [String: IndexItem],
        children: [String: [String]],
        curation: Curation
    ) -> String {
        if item.isCondensed {
            return "原位保留，内部条目已收起"
        }

        let directChildren = (children[item.id] ?? []).compactMap { nodes[$0] }
        if item.isRoot {
            var folders: [IndexItem] = []
            var seen = Set<String>()
            for id in curation.overviewOrder[item.location] ?? [] {
                if let node = nodes[id], directChildren.contains(where: { $0.id == id }) {
                    folders.append(node)
                    seen.insert(id)
                }
            }
            folders.append(contentsOf: directChildren.filter {
                $0.isFolderLike && !seen.contains($0.id)
            })
            let names = folders.prefix(3).map { displayName(for: $0, curation: curation) }
            guard !names.isEmpty else { return "暂无分类" }
            let more = folders.count > 3 ? " 等 \(folders.count) 个分类" : ""
            return names.joined(separator: "、") + more
        }

        if directChildren.isEmpty { return "空文件夹" }

        let files = directChildren.filter { !$0.isFolderLike }
        if files.count >= 5,
           files.count == directChildren.count,
           let firstKind = files.first?.kind,
           files.allSatisfy({ $0.kind == firstKind }) {
            return "\(files.count.formatted()) \(noun(for: firstKind)) · \(Fmt.bytes(item.sizeBytes))"
        }

        if directChildren.count == 1,
           let onlyFolder = directChildren.first,
           onlyFolder.isFolderLike {
            let childrenOfChild = (children[onlyFolder.id] ?? []).compactMap { nodes[$0] }
            if !childrenOfChild.isEmpty {
                let childFiles = childrenOfChild.filter { !$0.isFolderLike }
                if childFiles.count >= 5,
                   childFiles.count == childrenOfChild.count,
                   let childKind = childFiles.first?.kind,
                   childFiles.allSatisfy({ $0.kind == childKind }) {
                    return "\(childFiles.count.formatted()) \(noun(for: childKind)) · \(Fmt.bytes(item.sizeBytes))"
                }
                let names = childrenOfChild.prefix(3).map {
                    shorten(displayName(for: $0, curation: curation))
                }
                let more = childrenOfChild.count > 3 ? " 等 \(childrenOfChild.count.formatted()) 项" : ""
                return names.joined(separator: "、") + more
            }
        }

        let folders = directChildren.filter(\.isFolderLike)
        let ordered = folders + files
        let names = ordered.prefix(3).map {
            shorten(displayName(for: $0, curation: curation))
        }
        let more = directChildren.count > 3 ? " 等 \(directChildren.count.formatted()) 项" : ""
        return names.joined(separator: "、") + more
    }

    private static func displayName(for item: IndexItem, curation: Curation) -> String {
        if item.isRoot { return item.location.label }
        if item.parentID == item.location.rootID { return curation.meta(for: item).title }
        return item.name
    }

    private static func shorten(_ value: String, limit: Int = 26) -> String {
        value.count > limit ? String(value.prefix(limit - 1)) + "…" : value
    }

    private static func noun(for kind: FileKind) -> String {
        switch kind {
        case .image: return "张图片"
        case .audio: return "个音频"
        case .video: return "个视频"
        case .pdf: return "个 PDF"
        case .document: return "个文稿"
        case .spreadsheet: return "个表格"
        case .presentation: return "个演示文稿"
        case .markdown: return "个 Markdown"
        case .text: return "个文本"
        case .code: return "个代码文件"
        case .archive: return "个压缩包"
        case .ebook: return "本电子书"
        case .knowledgeBase: return "个离线知识库"
        case .discImage: return "个磁盘映像"
        case .link: return "个链接"
        case .data: return "个数据文件"
        default: return "个文件"
        }
    }
}
