import Foundation
import CoreSpotlight

enum SpotlightState: Equatable {
    case disabled
    case idle
    case indexing
    case ready(Int)
    case failed(String)
}

final class SpotlightIndexer {
    static let domainIdentifier = "local.liuzhaoyang.indexcenter.items"
    static let overviewIdentifier = "__indexcenter_overview__"

    private static let version = "indexcenter-v1"
    private static let defaultsKey = "IndexCenter.SpotlightFingerprint.v1"
    private let queue = DispatchQueue(label: "local.indexcenter.spotlight", qos: .utility)

    static func candidates(from allIDs: [String], nodes: [String: IndexItem]) -> [IndexItem] {
        let excludedPrefixes = [
            "desktop::05_游戏/CIP-Lite-1.21.1/",
            "documents::04_游戏/AliceInCradle Mac ver030/BepInEx/"
        ]
        let allowedExceptions: Set<String> = [
            "desktop::05_游戏/CIP-Lite-1.21.1/使用说明.md"
        ]

        var result: [IndexItem] = []
        result.reserveCapacity(min(allIDs.count, 1200))

        for id in allIDs {
            guard let item = nodes[id] else { continue }
            if item.isRoot {
                result.append(item)
                continue
            }
            if allowedExceptions.contains(id) {
                result.append(item)
                continue
            }
            if excludedPrefixes.contains(where: { id.hasPrefix($0) }) {
                continue
            }
            if item.kind == .code || item.kind == .data {
                continue
            }
            result.append(item)
        }
        return result
    }

    static func fingerprint(for items: [IndexItem], curation: Curation) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        func mix(_ value: String) {
            for byte in value.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 1_099_511_628_211
            }
        }
        mix(version)
        for item in items.sorted(by: { $0.id < $1.id }) {
            let meta = curation.meta(for: item)
            let millis = Int64((item.modified.timeIntervalSince1970 * 1000).rounded())
            mix("\(item.id)|\(millis)|\(item.sizeBytes)|\(item.fileCount)|\(item.kind.rawValue)|\(meta.title)|\(meta.blurb)")
        }
        return String(format: "%016llx-%d", hash, items.count)
    }

    static func savedFingerprint() -> String? {
        UserDefaults.standard.string(forKey: defaultsKey)
    }

    func rebuild(
        items: [IndexItem],
        curation: Curation,
        fingerprint: String,
        summaries: [String: String] = [:],
        completion: @escaping (Result<Int, Error>) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            let searchableItems = [self.overviewItem()] + items.map {
                self.searchableItem($0, curation: curation, summaries: summaries)
            }
            let index = CSSearchableIndex.default()

            index.deleteSearchableItems(withDomainIdentifiers: [Self.domainIdentifier]) { deleteError in
                if let deleteError {
                    self.finish(.failure(deleteError), completion: completion)
                    return
                }
                index.indexSearchableItems(searchableItems) { indexError in
                    if let indexError {
                        self.finish(.failure(indexError), completion: completion)
                    } else {
                        UserDefaults.standard.set(fingerprint, forKey: Self.defaultsKey)
                        self.finish(.success(items.count), completion: completion)
                    }
                }
            }
        }
    }

    private func finish(_ result: Result<Int, Error>, completion: @escaping (Result<Int, Error>) -> Void) {
        DispatchQueue.main.async {
            completion(result)
        }
    }

    private func searchableItem(
        _ item: IndexItem,
        curation: Curation,
        summaries: [String: String]
    ) -> CSSearchableItem {
        let meta = curation.meta(for: item)
        let attributes = CSSearchableItemAttributeSet(itemContentType: "public.item")
        let autoSummary = summaries[item.id] ?? meta.blurb

        if item.isRoot {
            attributes.title = "\(item.location.label) · 索引中心"
            attributes.contentDescription = "\(item.location.label) — \(autoSummary)"
        } else if item.isDirectory && !item.isPackage {
            attributes.title = meta.title
            attributes.contentDescription = "\(item.location.label) / \(item.relPath) · \(autoSummary)"
        } else {
            attributes.title = item.name
            let size = item.isDirectory ? "" : " · \(Fmt.bytes(item.sizeBytes))"
            attributes.contentDescription = "\(item.location.label) / \(item.relPath) · \(item.kind.label)\(size)"
        }
        attributes.displayName = attributes.title
        attributes.contentType = "public.item"
        attributes.contentModificationDate = item.modified

        var keywords: Set<String> = [
            "索引中心", item.location.label, item.kind.label, meta.title, autoSummary
        ]
        if !item.name.isEmpty { keywords.insert(item.name) }
        if !item.ext.isEmpty { keywords.insert(item.ext) }
        for component in item.relPath.split(separator: "/") {
            keywords.insert(String(component))
        }
        attributes.keywords = Array(keywords)

        return CSSearchableItem(
            uniqueIdentifier: item.id,
            domainIdentifier: Self.domainIdentifier,
            attributeSet: attributes
        )
    }

    private func overviewItem() -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(itemContentType: "public.item")
        attributes.title = "索引中心"
        attributes.displayName = "索引中心"
        attributes.contentDescription = "本地资料索引：下载、桌面与文稿。按回车打开总览。"
        attributes.contentType = "public.item"
        attributes.keywords = ["索引中心", "索引", "文件", "下载", "桌面", "文稿", "目录"]
        return CSSearchableItem(
            uniqueIdentifier: Self.overviewIdentifier,
            domainIdentifier: Self.domainIdentifier,
            attributeSet: attributes
        )
    }
}
