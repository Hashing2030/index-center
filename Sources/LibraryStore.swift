import Foundation
import SwiftUI
import AppKit
import CoreServices
import CoreSpotlight

final class LibraryStore: ObservableObject {
    @Published var roots: [LocationID: IndexItem] = [:]
    @Published var nodes: [String: IndexItem] = [:]
    @Published var childrenMap: [String: [String]] = [:]
    @Published var allIDs: [String] = []
    @Published var errors: [LocationID: String] = [:]
    @Published var scannedAt: Date?
    @Published var isScanning = false
    @Published var scanDuration: TimeInterval = 0

    @Published var section: SidebarSection = .overview
    @Published var path: [String] = []
    @Published var selectedID: String?
    @Published var isInspectorPresented = true
    @Published var sort: SortOption = .name

    @Published var searchText: String = "" {
        didSet {
            if oldValue != searchText { recomputeSearch() }
        }
    }
    @Published var searchFilter: SearchFilter = .all {
        didSet {
            if oldValue != searchFilter { recomputeSearch() }
        }
    }
    @Published var searchResults: [IndexItem] = []
    @Published var searchTotalCount = 0
    @Published var refreshToken = 0

    @Published var spotlightState: SpotlightState = .idle
    @Published var spotlightNotice: String?
    @Published var moveCandidate: IndexItem?
    @Published var deleteCandidate: IndexItem?
    @Published var operationError: String?
    @Published var lastMoveUndo: MoveUndoRecord?
    @Published var namePrompt: FolderNamePrompt?

    private let curation = Curation.shared
    private let cacheStore = ScanCacheStore.shared
    private let spotlightEnabled: Bool
    private let spotlightIndexer = SpotlightIndexer()
    private var spotlightFingerprint: String?
    private var pendingSpotlightID: String?
    private var pendingSelectionID: String?

    private var started = false
    private var lastSnapshot: ScanResult?
    private var pendingForcedDirectories: Set<String> = []
    private var pendingFullReload = false
    private var needsReload = false
    private var latestEventID: FSEventStreamEventId = 0
    private var persistedEventID: FSEventStreamEventId = 0
    private var watcher: FileSystemWatcher?
    private var autoRefreshWorkItem: DispatchWorkItem?

    init(spotlightEnabled: Bool = true) {
        self.spotlightEnabled = spotlightEnabled
        if spotlightEnabled {
            self.spotlightFingerprint = SpotlightIndexer.savedFingerprint()
        } else {
            self.spotlightState = .disabled
        }

        if let cache = cacheStore.load() {
            self.lastSnapshot = cache.snapshot
            self.latestEventID = cache.lastEventID
            self.persistedEventID = cache.lastEventID
            self.roots = cache.snapshot.roots
            self.nodes = cache.snapshot.nodes
            self.childrenMap = cache.snapshot.children
            self.allIDs = cache.snapshot.allIDs
            self.errors = cache.snapshot.errors
            self.scannedAt = cache.snapshot.scannedAt
            self.scanDuration = cache.snapshot.duration
            recomputeSearch()
            syncSpotlight()
        }

        start()
        startScan()
    }

    deinit {
        autoRefreshWorkItem?.cancel()
    }

    // MARK: - Live scanning and incremental cache

    func start() {
        guard !started else { return }
        started = true

        let rootPaths = LocationID.allCases.map { $0.rootURL.path }
        watcher = FileSystemWatcher(paths: rootPaths, sinceEventID: persistedEventID) { [weak self] paths, latestID, needsBroaderScan in
            self?.handleFileEvents(paths: paths, latestEventID: latestID, needsBroaderScan: needsBroaderScan)
        }
    }

    /// Incremental refresh: reuse cached directory subtrees and reread only changed or forced ones.
    func reload() {
        startScan(forceFull: false)
    }

    /// Explicit refresh from the toolbar or menu: rereads all indexed directories.
    func fullReload() {
        startScan(forceFull: true)
    }

    func reloadIfStale() {
        guard !isScanning else { return }
        if let scannedAt, Date().timeIntervalSince(scannedAt) < 2 { return }
        startScan(forceFull: false)
    }

    private func startScan(forceFull: Bool = false) {
        if forceFull {
            pendingFullReload = true
        }
        if isScanning {
            needsReload = true
            return
        }

        let fullScan = pendingFullReload || lastSnapshot == nil
        let previous = fullScan ? nil : lastSnapshot
        let forced = fullScan ? [] : pendingForcedDirectories
        let eventSnapshot = latestEventID
        pendingForcedDirectories.removeAll()
        pendingFullReload = false
        needsReload = false
        isScanning = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = IndexScanner().scan(previous: previous, forcedDirectoryIDs: forced)
            DispatchQueue.main.async {
                self?.apply(result, eventID: eventSnapshot)
            }
        }
    }

    private func handleFileEvents(paths: [String], latestEventID: FSEventStreamEventId, needsBroaderScan: Bool) {
        self.latestEventID = max(self.latestEventID, latestEventID)

        if needsBroaderScan {
            pendingFullReload = true
        } else {
            for path in paths {
                guard let parentDirectoryID = parentDirectoryID(forEventPath: path) else { continue }
                pendingForcedDirectories.formUnion(ancestorDirectoryIDs(for: parentDirectoryID))
            }
        }

        if needsBroaderScan || !paths.isEmpty {
            scheduleAutoRefresh()
        }
    }

    private func scheduleAutoRefresh() {
        autoRefreshWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.reload()
        }
        autoRefreshWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func parentDirectoryID(forEventPath path: String) -> String? {
        let cleanedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        for location in LocationID.allCases {
            let rootPath = location.rootURL.standardizedFileURL.path
            if cleanedPath == rootPath {
                return location.rootID
            }
            if cleanedPath.hasPrefix(rootPath + "/") {
                let relative = String(cleanedPath.dropFirst(rootPath.count + 1))
                let parent = (relative as NSString).deletingLastPathComponent
                return parent.isEmpty ? location.rootID : "\(location.rawValue)::\(parent)"
            }
        }
        return nil
    }

    private func ancestorDirectoryIDs(for directoryID: String) -> Set<String> {
        guard let separator = directoryID.range(of: "::") else { return [] }
        let prefix = String(directoryID[..<separator.lowerBound]) + "::"
        let relative = String(directoryID[separator.upperBound...])
        var ancestors: Set<String> = [prefix]
        guard !relative.isEmpty else { return ancestors }

        var running = prefix
        for component in relative.split(separator: "/") {
            running += (running.hasSuffix("::") ? "" : "/") + component
            ancestors.insert(running)
        }
        return ancestors
    }

    private func apply(_ result: ScanResult, eventID: FSEventStreamEventId) {
        roots = result.roots
        nodes = result.nodes
        childrenMap = result.children
        allIDs = result.allIDs
        errors = result.errors
        scannedAt = result.scannedAt
        scanDuration = result.duration
        refreshToken += 1
        isScanning = false
        lastSnapshot = result
        latestEventID = max(latestEventID, eventID)
        persistedEventID = max(persistedEventID, eventID)

        if let selectedID, nodes[selectedID] == nil {
            self.selectedID = nil
        }

        switch section {
        case .overview:
            path = []
        case .location(let location):
            if roots[location] == nil {
                section = .overview
                path = []
            } else {
                let valid = path.filter { nodes[$0] != nil }
                if valid.isEmpty {
                    path = [location.rootID]
                } else {
                    path = valid
                    if let last = valid.last, let item = nodes[last], item.location != location {
                        path = [location.rootID]
                    }
                }
            }
        }

        if let pendingSelectionID {
            self.pendingSelectionID = nil
            if let item = nodes[pendingSelectionID], item.parentID == path.last {
                selectedID = pendingSelectionID
                isInspectorPresented = true
            }
        }

        recomputeSearch()
        resolvePendingSpotlightTarget()
        syncSpotlight()
        cacheStore.save(snapshot: result, lastEventID: persistedEventID)

        if needsReload {
            let full = pendingFullReload
            needsReload = false
            pendingFullReload = false
            startScan(forceFull: full)
        }
    }

    // MARK: - Sidebar and navigation

    var sidebarSelection: SidebarItem {
        if case .location(let location) = section { return .location(location) }
        return .overview
    }

    func selectSidebar(_ item: SidebarItem) {
        switch item {
        case .overview: openOverview()
        case .location(let location): openLocation(location)
        }
    }

    var currentFolder: IndexItem? {
        guard let id = path.last else { return nil }
        return nodes[id]
    }

    var selectedItem: IndexItem? {
        guard let selectedID else { return nil }
        return nodes[selectedID]
    }

    func openOverview() {
        section = .overview
        path = []
        selectedID = nil
    }

    func openLocation(_ location: LocationID) {
        section = .location(location)
        path = [location.rootID]
        selectedID = nil
    }

    func openFolder(_ item: IndexItem) {
        guard item.canBrowse else {
            selectItem(item)
            return
        }
        section = .location(item.location)
        path = ancestorChain(for: item)
        selectedID = nil
    }

    /// Navigates the main window to a result from content search (or any other
    /// external list), selecting files that live inside a browsable folder.
    func revealInApp(_ item: IndexItem) {
        if item.isRoot {
            openLocation(item.location)
            return
        }
        if item.canBrowse {
            openFolder(item)
            return
        }
        if !searchText.isEmpty { searchText = "" }
        if searchFilter != .all { searchFilter = .all }
        let chain = ancestorChain(for: item)
        section = .location(item.location)
        path = Array(chain.dropLast())
        selectedID = item.id
        isInspectorPresented = true
    }

    func goBack() {
        guard path.count > 1 else { return }
        path.removeLast()
        selectedID = nil
    }

    func selectItem(_ item: IndexItem) {
        selectedID = item.id
        isInspectorPresented = true
    }

    func activate(_ item: IndexItem) {
        if item.canBrowse {
            openFolder(item)
        } else {
            selectItem(item)
        }
    }

    func clearSearch() {
        searchText = ""
        searchFilter = .all
    }

    private func ancestorChain(for item: IndexItem) -> [String] {
        var chain: [String] = [item.id]
        var parent = item.parentID
        while let parentID = parent, let node = nodes[parentID] {
            chain.append(parentID)
            parent = node.parentID
        }
        return chain.reversed()
    }

    // MARK: - Querying

    func children(of folderID: String) -> [IndexItem] {
        (childrenMap[folderID] ?? []).compactMap { nodes[$0] }
    }

    func childFolders(of folderID: String) -> [IndexItem] {
        children(of: folderID)
            .filter(\.isFolderLike)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func childFiles(of folderID: String) -> [IndexItem] {
        sortItems(children(of: folderID).filter { !$0.isFolderLike })
    }

    func sortItems(_ items: [IndexItem]) -> [IndexItem] {
        switch sort {
        case .name:
            return items.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        case .modified:
            return items.sorted {
                if $0.modified == $1.modified {
                    return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
                return $0.modified > $1.modified
            }
        case .size:
            return items.sorted {
                if $0.sizeBytes == $1.sizeBytes {
                    return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
                return $0.sizeBytes > $1.sizeBytes
            }
        }
    }

    func topLevelFolders(for location: LocationID) -> [IndexItem] {
        guard let root = roots[location] else { return [] }
        let all = children(of: root.id).filter(\.isFolderLike)
        var ordered: [IndexItem] = []
        var seen = Set<String>()
        for id in curation.overviewOrder[location] ?? [] {
            if let item = nodes[id], all.contains(where: { $0.id == id }) {
                ordered.append(item)
                seen.insert(id)
            }
        }
        let extras = all.filter { !seen.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        ordered.append(contentsOf: extras)
        return ordered
    }

    func rootLevelFiles(for location: LocationID) -> [IndexItem] {
        guard let root = roots[location] else { return [] }
        return sortItems(children(of: root.id).filter { !$0.isFolderLike })
    }

    func summary(for item: IndexItem) -> String {
        ContentSummary.make(
            for: item,
            nodes: nodes,
            children: childrenMap,
            curation: curation
        )
    }

    func breadcrumbNodes() -> [IndexItem] {
        path.compactMap { nodes[$0] }
    }

    func pathNodes(to folderID: String) -> [IndexItem] {
        guard let node = nodes[folderID] else { return [] }
        return ancestorChain(for: node).compactMap { nodes[$0] }
    }

    func openExternal(_ item: IndexItem) {
        NSWorkspace.shared.open(item.url)
    }

    func revealInFinder(_ item: IndexItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func copyPath(_ item: IndexItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.url.path, forType: .string)
    }

    // MARK: - Move, undo, and delete (system Trash)

    func canModify(_ item: IndexItem) -> Bool {
        !item.isRoot && !item.isProtected
    }

    func requestMove(_ item: IndexItem) {
        guard canModify(item) else {
            operationError = "“\(item.name)”在原索引中标为原位保留，不能移动。"
            return
        }
        moveCandidate = item
    }

    func requestDelete(_ item: IndexItem) {
        guard canModify(item) else {
            operationError = "“\(item.name)”在原索引中标为原位保留，不能删除。"
            return
        }
        deleteCandidate = item
    }

    func confirmDeleteCandidate() {
        guard let item = deleteCandidate else { return }
        deleteCandidate = nil
        _ = moveItemToTrash(item)
    }

    /// Returns `nil` when the move is allowed, otherwise a user-facing reason.
    func moveValidation(item: IndexItem, to destination: IndexItem) -> String? {
        guard !item.isRoot else { return "位置根目录不能移动。" }
        guard !item.isProtected else { return "“\(item.name)”在原索引中标为原位保留，不能移动。" }
        guard let currentItem = nodes[item.id] else { return "项目已不存在，索引可能已更新。" }
        guard destination.isDirectory, !destination.isPackage, destination.canBrowse else {
            return "只能移动到普通文件夹。"
        }
        guard nodes[destination.id]?.isDirectory == true else { return "目标文件夹已不存在。" }
        guard !destination.isProtected else { return "“\(destination.name)”原位保留，不能作为放置位置。" }
        if destination.id == currentItem.parentID {
            return "它已经在这个文件夹里。"
        }

        let sourcePath = currentItem.url.standardizedFileURL.path
        let destinationPath = destination.url.standardizedFileURL.path
        if destinationPath == sourcePath || destinationPath.hasPrefix(sourcePath + "/") {
            return "不能移动到自身或自己的子文件夹。"
        }

        let targetURL = destination.url.appendingPathComponent(currentItem.name)
        if FileManager.default.fileExists(atPath: targetURL.path) {
            return "目标位置已有同名项目“\(currentItem.name)”。"
        }
        return nil
    }

    func destinationFolders(in folderID: String, for item: IndexItem) -> [IndexItem] {
        let sourcePath = nodes[item.id]?.url.standardizedFileURL.path
        return childFolders(of: folderID).filter { child in
            guard child.canBrowse, !child.isProtected else { return false }
            if let sourcePath {
                let childPath = child.url.standardizedFileURL.path
                if childPath == sourcePath || childPath.hasPrefix(sourcePath + "/") {
                    return false
                }
            }
            return true
        }
    }

    @discardableResult
    func performMove(_ item: IndexItem, to destination: IndexItem) -> Bool {
        if let reason = moveValidation(item: item, to: destination) {
            operationError = reason
            return false
        }
        guard let currentItem = nodes[item.id] else { return false }
        let sourceURL = currentItem.url
        let movedURL = destination.url.appendingPathComponent(currentItem.name)
        let originalParentID = currentItem.parentID ?? currentItem.location.rootID

        do {
            try FileManager.default.moveItem(at: sourceURL, to: movedURL)
        } catch {
            operationError = "移动失败：\(error.localizedDescription)"
            return false
        }

        lastMoveUndo = MoveUndoRecord(
            itemName: currentItem.name,
            originalURL: sourceURL,
            movedURL: movedURL,
            originalParentID: originalParentID,
            destinationID: destination.id
        )
        if selectedID == currentItem.id { selectedID = nil }
        refreshAfterMutation(affectedParentIDs: [originalParentID, destination.id])
        return true
    }

    func moveDropped(ids: [String], to destination: IndexItem) -> Bool {
        guard let firstID = ids.first, let item = nodes[firstID] else { return false }
        if destination.id == item.parentID { return false }
        return performMove(item, to: destination)
    }

    func undoLastMove() {
        guard let undo = lastMoveUndo else { return }
        let fm = FileManager.default
        guard fm.fileExists(atPath: undo.movedURL.path) else {
            operationError = "撤销失败：项目已不在移动后的位置。"
            lastMoveUndo = nil
            return
        }
        guard !fm.fileExists(atPath: undo.originalURL.path) else {
            operationError = "撤销失败：原位置已有同名项目，未覆盖。"
            return
        }

        do {
            try fm.moveItem(at: undo.movedURL, to: undo.originalURL)
        } catch {
            operationError = "撤销失败：\(error.localizedDescription)"
            return
        }

        lastMoveUndo = nil
        selectedID = nil
        refreshAfterMutation(affectedParentIDs: [undo.originalParentID, undo.destinationID])
    }

    /// Moves a file or an entire folder to the system Trash (recursive, recoverable).
    @discardableResult
    func moveItemToTrash(_ item: IndexItem) -> URL? {
        guard canModify(item) else {
            operationError = "“\(item.name)”在原索引中标为原位保留，不能删除。"
            return nil
        }
        guard let currentItem = nodes[item.id], FileManager.default.fileExists(atPath: currentItem.url.path) else {
            operationError = "删除失败：项目已不存在。"
            return nil
        }

        var trashedURL: NSURL?
        do {
            try FileManager.default.trashItem(at: currentItem.url, resultingItemURL: &trashedURL)
        } catch {
            operationError = "移到废纸篓失败：\(error.localizedDescription)"
            return nil
        }

        if selectedID == currentItem.id { selectedID = nil }
        lastMoveUndo = nil
        let parentID = currentItem.parentID ?? currentItem.location.rootID
        refreshAfterMutation(affectedParentIDs: [parentID])
        return trashedURL as URL?
    }

    // MARK: - Create and rename folders

    func canCreateFolder(in folder: IndexItem) -> Bool {
        guard let current = nodes[folder.id] else { return false }
        return current.isDirectory && current.canBrowse && !current.isProtected
    }

    func canRenameFolder(_ item: IndexItem) -> Bool {
        guard let current = nodes[item.id] else { return false }
        return current.isDirectory && !current.isPackage && current.canBrowse && canModify(current)
    }

    func requestNewFolder(in folder: IndexItem) {
        guard canCreateFolder(in: folder), let current = nodes[folder.id] else {
            operationError = "这个位置在原索引中标为原位保留，不能新建文件夹。"
            return
        }
        namePrompt = FolderNamePrompt(
            mode: .create(parentID: current.id),
            initialName: suggestedFolderName(in: current)
        )
    }

    func requestRenameFolder(_ item: IndexItem) {
        guard canRenameFolder(item), let current = nodes[item.id] else {
            operationError = "这个位置在原索引中标为原位保留，不能重命名。"
            return
        }
        guard !path.contains(current.id) else {
            operationError = "请回到上一级，再重命名当前所在的文件夹。"
            return
        }
        namePrompt = FolderNamePrompt(mode: .rename(itemID: current.id), initialName: current.name)
    }

    /// Returns `nil` on success, otherwise a user-facing reason.
    @discardableResult
    func submitNamePrompt(_ rawName: String) -> String? {
        guard let prompt = namePrompt else { return nil }
        let result: String?
        switch prompt.mode {
        case .create(let parentID):
            result = createFolder(named: rawName, in: parentID)
        case .rename(let itemID):
            result = renameFolder(itemID, to: rawName)
        }
        if result == nil { namePrompt = nil }
        return result
    }

    /// Creates a real folder on disk inside the currently indexed folder.
    @discardableResult
    func createFolder(named rawName: String, in parentID: String) -> String? {
        guard let parent = nodes[parentID], canCreateFolder(in: parent) else {
            return "这个位置不能新建文件夹。"
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let issue = folderNameIssue(name, in: parent, excluding: nil) { return issue }

        let url = parent.url.appendingPathComponent(name, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        } catch {
            return "新建文件夹失败：\(error.localizedDescription)"
        }

        selectedID = nil
        pendingSelectionID = folderChildID(parent: parent, name: name)
        refreshAfterMutation(affectedParentIDs: [parentID])
        return nil
    }

    /// Renames a real folder on disk (and lets the index follow its new path).
    @discardableResult
    func renameFolder(_ itemID: String, to rawName: String) -> String? {
        guard let item = nodes[itemID], canRenameFolder(item) else {
            return "这个文件夹不能重命名。"
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name == item.name { return nil }

        guard let parentID = item.parentID, let parent = nodes[parentID] else {
            return "找不到这个文件夹的上一级位置。"
        }
        if let issue = folderNameIssue(name, in: parent, excluding: item) { return issue }

        let destination = parent.url.appendingPathComponent(name, isDirectory: true)
        do {
            try FileManager.default.moveItem(at: item.url, to: destination)
        } catch {
            return "重命名失败：\(error.localizedDescription)"
        }

        selectedID = nil
        lastMoveUndo = nil
        pendingSelectionID = folderChildID(parent: parent, name: name)
        refreshAfterMutation(affectedParentIDs: [parentID])
        return nil
    }

    private func suggestedFolderName(in folder: IndexItem) -> String {
        let base = "新建文件夹"
        var candidate = base
        var suffix = 2
        while FileManager.default.fileExists(atPath: folder.url.appendingPathComponent(candidate, isDirectory: true).path), suffix < 1000 {
            candidate = "\(base) \(suffix)"
            suffix += 1
        }
        return candidate
    }

    private func folderNameIssue(_ name: String, in parent: IndexItem, excluding item: IndexItem?) -> String? {
        if name.isEmpty { return "文件夹名称不能为空。" }
        if name == "." || name == ".." { return "这个名称不能用。" }
        if name.contains("/") || name.contains(":") || name.contains("\0") {
            return "文件夹名称不能包含“/”或“:”。"
        }
        if name.hasPrefix(".") { return "文件夹名称不能以“.”开头。" }
        if name.utf8.count > 255 { return "文件夹名称太长。" }

        let target = parent.url.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: target.path) {
            if let item {
                if item.url.standardizedFileURL.path == target.standardizedFileURL.path { return nil }
                let lhs = try? item.url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
                let rhs = try? target.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
                if let lhs, let rhs, (lhs as AnyObject).isEqual(rhs) { return nil }
            }
            return "这里已有同名项目“\(name)”。"
        }
        return nil
    }

    private func folderChildID(parent: IndexItem, name: String) -> String {
        parent.isRoot ? parent.id + name : parent.id + "/" + name
    }

    private func refreshAfterMutation(affectedParentIDs: Set<String>) {
        pendingForcedDirectories.formUnion(affectedParentIDs)
        startScan(forceFull: false)
    }

    // MARK: - Search

    private func normalized(_ value: String) -> String {
        value.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "zh_CN")
        ).lowercased()
    }

    private func recomputeSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty else {
            searchResults = []
            searchTotalCount = 0
            return
        }

        let foldedTokens = tokens.map(normalized)
        let foldedQuery = normalized(query)
        var scored: [(item: IndexItem, score: Int)] = []

        for id in allIDs {
            guard let item = nodes[id] else { continue }
            let meta = curation.meta(for: item)
            let haystack = normalized([
                item.name,
                item.relPath,
                item.kind.label,
                meta.title,
                summary(for: item),
                meta.badge ?? ""
            ].joined(separator: " "))

            guard foldedTokens.allSatisfy({ haystack.contains($0) }) else { continue }

            let foldedName = normalized(item.name)
            let foldedMetaTitle = normalized(meta.title)
            var score = 10
            if foldedName == foldedQuery {
                score = 0
            } else if foldedName.hasPrefix(foldedQuery) {
                score = 1
            } else if foldedName.contains(foldedQuery) {
                score = 2
            } else if foldedMetaTitle.contains(foldedQuery) {
                score = 3
            } else if normalized(item.relPath).contains(foldedQuery) {
                score = 4
            }
            scored.append((item, score))
        }

        scored.sort {
            if $0.score != $1.score { return $0.score < $1.score }
            if $0.item.modified != $1.item.modified { return $0.item.modified > $1.item.modified }
            return $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending
        }

        let filtered = scored.map(\.item).filter { searchFilter.includes($0) }
        searchTotalCount = filtered.count
        searchResults = Array(filtered.prefix(600))
    }

    // MARK: - Spotlight

    private func syncSpotlight() {
        guard spotlightEnabled else {
            spotlightState = .disabled
            return
        }
        guard !roots.isEmpty else {
            spotlightState = .idle
            return
        }

        let items = SpotlightIndexer.candidates(from: allIDs, nodes: nodes)
        let fingerprint = SpotlightIndexer.fingerprint(for: items, curation: curation)
        if fingerprint == spotlightFingerprint {
            if case .indexing = spotlightState { return }
            spotlightState = .ready(items.count)
            return
        }

        spotlightFingerprint = fingerprint
        spotlightState = .indexing
        let summaries = Dictionary(uniqueKeysWithValues: items.map { ($0.id, summary(for: $0)) })
        spotlightIndexer.rebuild(
            items: items,
            curation: curation,
            fingerprint: fingerprint,
            summaries: summaries
        ) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let count):
                self.spotlightState = .ready(count)
            case .failure(let error):
                self.spotlightFingerprint = nil
                self.spotlightState = .failed(error.localizedDescription)
            }
        }
    }

    var sidebarSpotlightLine: String {
        switch spotlightState {
        case .disabled: return "聚焦搜索未启用"
        case .idle: return "正在准备聚焦索引"
        case .indexing: return "正在同步聚焦索引"
        case .ready(let count): return "已接入聚焦 · \(count.formatted()) 项"
        case .failed: return "聚焦索引暂未同步"
        }
    }

    var spotlightCandidateCount: Int {
        SpotlightIndexer.candidates(from: allIDs, nodes: nodes).count
    }

    var spotlightFootline: String {
        switch spotlightState {
        case .disabled: return "聚焦搜索：未启用。"
        case .idle: return "聚焦搜索：正在准备。"
        case .indexing: return "聚焦搜索：正在同步精选条目…"
        case .ready(let count):
            return "聚焦搜索：已收录 \(count.formatted()) 个精选条目。在 ⌘Space 的聚焦结果中回车，会来到本应用打开对应位置；大型游戏资源和开发文件只保留目录层级。"
        case .failed(let message):
            return "聚焦搜索：暂未同步（\(message)）。重新扫描会再试一次。"
        }
    }

    var cacheFootline: String {
        guard let snapshot = lastSnapshot else { return "" }
        return "上次刷新：复用 \(snapshot.reusedDirectoryCount.formatted()) 个未变目录，重扫 \(snapshot.rescannedDirectoryCount.formatted()) 个目录。"
    }

    func handleSpotlightActivity(_ activity: NSUserActivity) {
        guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else {
            return
        }
        pendingSpotlightID = identifier
        NSApp.activate(ignoringOtherApps: true)
        resolvePendingSpotlightTarget()
    }

    private func resolvePendingSpotlightTarget() {
        guard let identifier = pendingSpotlightID else { return }
        if isScanning { return }

        if identifier == SpotlightIndexer.overviewIdentifier {
            pendingSpotlightID = nil
            clearSearch()
            openOverview()
            return
        }

        guard let item = nodes[identifier] else {
            pendingSpotlightID = nil
            spotlightNotice = "聚焦中的这个条目可能已被移动或删除。索引已重新扫描，请再试一次。"
            return
        }

        pendingSpotlightID = nil
        if !searchText.isEmpty { searchText = "" }
        if searchFilter != .all { searchFilter = .all }

        if item.isRoot {
            openLocation(item.location)
            return
        }
        if item.canBrowse {
            openFolder(item)
            return
        }

        let chain = ancestorChain(for: item)
        section = .location(item.location)
        path = Array(chain.dropLast())
        selectedID = item.id
        isInspectorPresented = true
    }
}
