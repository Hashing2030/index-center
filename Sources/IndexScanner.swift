import Foundation

final class IndexScanner {
    private static let packageExtensions: Set<String> = [
        "app", "framework", "bundle", "plugin", "kext", "appex",
        "xcodeproj", "xcassets", "photoslibrary", "epub"
    ]

    private let curation = Curation.shared
    private let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey,
        .contentModificationDateKey, .fileSizeKey
    ]

    private var previous: ScanResult?
    private var forced: Set<String> = []
    private var reusedDirectoryCount = 0
    private var rescannedDirectoryCount = 0

    /// Builds a snapshot, reusing unchanged directory subtrees from the previous snapshot.
    /// `forcedDirectoryIDs` marks directories that must be reread even when their mtime is unchanged
    /// (for example, when FSEvents reports an in-place file modification in that directory).
    func scan(previous: ScanResult? = nil, forcedDirectoryIDs: Set<String> = []) -> ScanResult {
        let start = Date()
        self.previous = previous
        self.forced = Self.expandingAncestors(forcedDirectoryIDs)
        self.reusedDirectoryCount = 0
        self.rescannedDirectoryCount = 0

        var result = ScanResult()
        let fm = FileManager.default

        for location in LocationID.allCases {
            let url = location.rootURL
            do {
                _ = try fm.contentsOfDirectory(atPath: url.path)
            } catch {
                result.errors[location] = Self.friendlyError(error)
                if let previous, let cachedRoot = previous.roots[location] {
                    copySubtree(cachedRoot.id, from: previous, into: &result)
                    result.roots[location] = cachedRoot
                }
                continue
            }

            if let root = buildDirectory(
                url: url,
                location: location,
                relativePath: "",
                parentID: nil,
                result: &result
            ) {
                result.roots[location] = root
            } else {
                result.errors[location] = "这个位置暂时无法读取。"
            }
        }

        result.condensedCount = result.nodes.values.filter(\.isCondensed).count
        result.packageCount = result.nodes.values.filter(\.isPackage).count
        result.reusedDirectoryCount = reusedDirectoryCount
        result.rescannedDirectoryCount = rescannedDirectoryCount
        result.scannedAt = Date()
        result.duration = Date().timeIntervalSince(start)
        return result
    }

    private static func itemID(_ location: LocationID, _ relativePath: String) -> String {
        "\(location.rawValue)::\(relativePath)"
    }

    private static func friendlyError(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain &&
            (nsError.code == NSFileReadNoPermissionError || nsError.code == NSFileReadNoSuchFileError) {
            if nsError.code == NSFileReadNoPermissionError {
                return "没有读取权限。请到“系统设置 → 隐私与安全性 → 文件与文件夹”允许“索引中心”访问。"
            }
            return "位置不存在或已被移动。"
        }
        return nsError.localizedDescription
    }

    private static func expandingAncestors(_ ids: Set<String>) -> Set<String> {
        var expanded = ids
        for id in ids {
            guard let separator = id.range(of: "::") else { continue }
            let prefix = String(id[..<separator.lowerBound]) + "::"
            let relative = String(id[separator.upperBound...])
            let parts = relative.split(separator: "/")
            var running = prefix
            expanded.insert(prefix)
            for part in parts.dropLast() {
                running += (running.hasSuffix("::") ? "" : "/") + part
                expanded.insert(running)
            }
        }
        return expanded
    }

    private func sameTimestamp(_ lhs: Date, _ rhs: Date) -> Bool {
        abs(lhs.timeIntervalSince1970 - rhs.timeIntervalSince1970) < 0.0005
    }

    @discardableResult
    private func copySubtree(_ id: String, from previous: ScanResult, into result: inout ScanResult) -> Int {
        guard result.nodes[id] == nil, let item = previous.nodes[id] else { return 0 }
        result.nodes[id] = item
        result.allIDs.append(id)
        var directoryCount = (item.isDirectory && !item.isPackage) ? 1 : 0
        guard let childIDs = previous.children[id], !childIDs.isEmpty else { return directoryCount }
        result.children[id] = childIDs
        for childID in childIDs {
            directoryCount += copySubtree(childID, from: previous, into: &result)
        }
        return directoryCount
    }

    private func buildDirectory(
        url: URL,
        location: LocationID,
        relativePath: String,
        parentID: String?,
        result: inout ScanResult
    ) -> IndexItem? {
        let id = Self.itemID(location, relativePath)
        let values = try? url.resourceValues(forKeys: keys)
        let ownModified = values?.contentModificationDate ?? .distantPast
        let isCondensed = curation.isCondensed(id)
        let isProtected = curation.isProtected(id)
        let name = relativePath.isEmpty ? location.label : url.lastPathComponent

        if !forced.contains(id),
           let previous,
           let cached = previous.nodes[id],
           cached.location == location,
           cached.relPath == relativePath,
           cached.isDirectory,
           !cached.isPackage,
           cached.isCondensed == isCondensed,
           let cachedDirectoryModified = cached.directoryModified,
           sameTimestamp(cachedDirectoryModified, ownModified) {
            reusedDirectoryCount += copySubtree(id, from: previous, into: &result)
            return cached
        }

        rescannedDirectoryCount += 1

        if isCondensed {
            var childIDs: [String] = []
            var count = 0
            var size: Int64 = 0

            for visibleName in curation.condensedVisibleFiles[id] ?? [] {
                let childURL = url.appendingPathComponent(visibleName, isDirectory: false)
                guard FileManager.default.fileExists(atPath: childURL.path),
                      let child = makeFile(
                          url: childURL,
                          location: location,
                          parentID: id,
                          result: &result
                      )
                else { continue }
                childIDs.append(child.id)
                count += 1
                size += child.sizeBytes
            }

            result.children[id] = childIDs
            let item = IndexItem(
                id: id,
                location: location,
                relPath: relativePath,
                name: name,
                kind: .folder,
                isDirectory: true,
                isPackage: false,
                isCondensed: true,
                isProtected: isProtected,
                sizeBytes: size,
                modified: ownModified,
                directoryModified: ownModified,
                fileCount: count,
                childCount: childIDs.count,
                parentID: parentID,
                childrenIDs: childIDs
            )
            result.nodes[id] = item
            result.allIDs.append(id)
            return item
        }

        let fm = FileManager.default
        var urls: [URL]
        do {
            urls = try fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            )
        } catch {
            urls = []
        }

        urls.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        var children: [IndexItem] = []
        var totalFiles = 0
        var totalSize: Int64 = 0

        for childURL in urls {
            let childName = childURL.lastPathComponent
            if childName.hasPrefix(".") { continue }
            if childName == "node_modules" { continue }

            let childValues = try? childURL.resourceValues(forKeys: keys)
            if childValues?.isSymbolicLink == true { continue }

            let isDirectory = childValues?.isDirectory ?? childURL.hasDirectoryPath
            let ext = childURL.pathExtension.lowercased()

            if isDirectory {
                if Self.packageExtensions.contains(ext) || childValues?.isPackage == true {
                    if let package = makePackage(
                        url: childURL,
                        location: location,
                        relativePath: childRelative(relativePath, childName),
                        parentID: id,
                        modified: childValues?.contentModificationDate ?? .distantPast,
                        result: &result
                    ) {
                        children.append(package)
                        totalFiles += package.fileCount
                    }
                    continue
                }

                let nextRelative = childRelative(relativePath, childName)
                if let child = buildDirectory(
                    url: childURL,
                    location: location,
                    relativePath: nextRelative,
                    parentID: id,
                    result: &result
                ) {
                    children.append(child)
                    totalFiles += child.fileCount
                    totalSize += child.sizeBytes
                }
            } else if let child = makeFile(
                url: childURL,
                location: location,
                parentID: id,
                result: &result
            ) {
                children.append(child)
                totalFiles += 1
                totalSize += child.sizeBytes
            }
        }

        children.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let childIDs = children.map(\.id)
        result.children[id] = childIDs

        let aggregateModified = children.map(\.modified).max() ?? ownModified
        let item = IndexItem(
            id: id,
            location: location,
            relPath: relativePath,
            name: name,
            kind: .folder,
            isDirectory: true,
            isPackage: false,
            isCondensed: false,
            isProtected: isProtected,
            sizeBytes: totalSize,
            modified: max(ownModified, aggregateModified),
            directoryModified: ownModified,
            fileCount: totalFiles,
            childCount: children.count,
            parentID: parentID,
            childrenIDs: childIDs
        )
        result.nodes[id] = item
        result.allIDs.append(id)
        return item
    }

    private func makeFile(
        url: URL,
        location: LocationID,
        parentID: String,
        result: inout ScanResult
    ) -> IndexItem? {
        let values = try? url.resourceValues(forKeys: keys)
        let name = url.lastPathComponent
        let relative = relativePath(for: url, location: location)
        let id = Self.itemID(location, relative)
        let ext = url.pathExtension.lowercased()
        let kind = FileKind.detect(extension: ext, isDirectory: false, isPackage: false)
        let size = Int64(values?.fileSize ?? 0)
        let modified = values?.contentModificationDate ?? .distantPast
        let item = IndexItem(
            id: id,
            location: location,
            relPath: relative,
            name: name,
            kind: kind,
            isDirectory: false,
            isPackage: false,
            isCondensed: false,
            isProtected: false,
            sizeBytes: size,
            modified: modified,
            directoryModified: nil,
            fileCount: 1,
            childCount: 0,
            parentID: parentID,
            childrenIDs: []
        )
        result.nodes[id] = item
        result.allIDs.append(id)
        return item
    }

    private func makePackage(
        url: URL,
        location: LocationID,
        relativePath: String,
        parentID: String,
        modified: Date,
        result: inout ScanResult
    ) -> IndexItem? {
        let id = Self.itemID(location, relativePath)
        let ext = url.pathExtension.lowercased()
        let kind = FileKind.detect(extension: ext, isDirectory: true, isPackage: true)
        let item = IndexItem(
            id: id,
            location: location,
            relPath: relativePath,
            name: url.lastPathComponent,
            kind: kind,
            isDirectory: true,
            isPackage: true,
            isCondensed: false,
            isProtected: false,
            sizeBytes: 0,
            modified: modified,
            directoryModified: nil,
            fileCount: 1,
            childCount: 0,
            parentID: parentID,
            childrenIDs: []
        )
        result.nodes[id] = item
        result.allIDs.append(id)
        return item
    }

    private func relativePath(for url: URL, location: LocationID) -> String {
        let rootPath = location.rootURL.standardizedFileURL.path
        let full = url.standardizedFileURL.path
        guard full.hasPrefix(rootPath) else { return url.lastPathComponent }
        return String(full.dropFirst(rootPath.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func childRelative(_ parent: String, _ child: String) -> String {
        parent.isEmpty ? child : "\(parent)/\(child)"
    }
}
