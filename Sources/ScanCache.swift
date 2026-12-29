import Foundation

struct ScanCacheFile: Codable {
    var schemaVersion: Int
    var snapshot: ScanResult
    var lastEventID: UInt64
}

extension ScanResult: Codable {
    private enum CodingKeys: String, CodingKey {
        case roots, nodes, children, allIDs, errors
        case condensedCount, packageCount, scannedAt, duration
        case reusedDirectoryCount, rescannedDirectoryCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let rawRoots = try container.decode([String: IndexItem].self, forKey: .roots)
        self.roots = Dictionary(uniqueKeysWithValues: rawRoots.compactMap { key, value in
            LocationID(rawValue: key).map { ($0, value) }
        })

        self.nodes = try container.decode([String: IndexItem].self, forKey: .nodes)
        self.children = try container.decode([String: [String]].self, forKey: .children)
        self.allIDs = try container.decode([String].self, forKey: .allIDs)

        let rawErrors = try container.decodeIfPresent([String: String].self, forKey: .errors) ?? [:]
        self.errors = Dictionary(uniqueKeysWithValues: rawErrors.compactMap { key, value in
            LocationID(rawValue: key).map { ($0, value) }
        })

        self.condensedCount = try container.decodeIfPresent(Int.self, forKey: .condensedCount) ?? 0
        self.packageCount = try container.decodeIfPresent(Int.self, forKey: .packageCount) ?? 0
        self.scannedAt = try container.decodeIfPresent(Date.self, forKey: .scannedAt) ?? Date()
        self.duration = try container.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        self.reusedDirectoryCount = try container.decodeIfPresent(Int.self, forKey: .reusedDirectoryCount) ?? 0
        self.rescannedDirectoryCount = try container.decodeIfPresent(Int.self, forKey: .rescannedDirectoryCount) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        let rawRoots = Dictionary(uniqueKeysWithValues: roots.map { ($0.key.rawValue, $0.value) })
        try container.encode(rawRoots, forKey: .roots)
        try container.encode(nodes, forKey: .nodes)
        try container.encode(children, forKey: .children)
        try container.encode(allIDs, forKey: .allIDs)

        let rawErrors = Dictionary(uniqueKeysWithValues: errors.map { ($0.key.rawValue, $0.value) })
        try container.encode(rawErrors, forKey: .errors)

        try container.encode(condensedCount, forKey: .condensedCount)
        try container.encode(packageCount, forKey: .packageCount)
        try container.encode(scannedAt, forKey: .scannedAt)
        try container.encode(duration, forKey: .duration)
        try container.encode(reusedDirectoryCount, forKey: .reusedDirectoryCount)
        try container.encode(rescannedDirectoryCount, forKey: .rescannedDirectoryCount)
    }
}

final class ScanCacheStore {
    static let shared = ScanCacheStore()
    static let schemaVersion = 2

    private let queue = DispatchQueue(label: "local.indexcenter.cache", qos: .utility)

    private var cacheURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("IndexCenter", isDirectory: true)
            .appendingPathComponent("scan-cache.plist", isDirectory: false)
    }

    func load() -> ScanCacheFile? {
        guard let url = cacheURL, let data = try? Data(contentsOf: url) else { return nil }
        guard let decodedData = try? (data as NSData).decompressed(using: .lzfse) as Data else { return nil }
        let decoder = PropertyListDecoder()
        guard let cache = try? decoder.decode(ScanCacheFile.self, from: decodedData),
              cache.schemaVersion == Self.schemaVersion,
              cache.snapshot.nodes.count == cache.snapshot.allIDs.count,
              cache.snapshot.roots.values.allSatisfy({ $0.directoryModified != nil })
        else {
            return nil
        }
        return cache
    }

    func save(snapshot: ScanResult, lastEventID: UInt64) {
        guard let url = cacheURL else { return }
        let cache = ScanCacheFile(
            schemaVersion: Self.schemaVersion,
            snapshot: snapshot,
            lastEventID: lastEventID
        )
        queue.async {
            do {
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                let data = try encoder.encode(cache)
                let compressed = try (data as NSData).compressed(using: .lzfse) as Data
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try compressed.write(to: url, options: .atomic)
            } catch {
                // A failed cache write must never block browsing.
            }
        }
    }
}
