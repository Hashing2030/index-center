import Foundation
import Network
import AppKit

/// Localhost-only JSON API so AI agents can read the complete UI state and
/// drive the same actions as a person without relying on screenshots.
final class AutomationServer {
    static let shared = AutomationServer()

    private let queue = DispatchQueue(label: "local.indexcenter.automation")
    private var listener: NWListener?
    private weak var store: LibraryStore?
    private var started = false
    private var port: UInt16?

    static var portFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/IndexCenter", isDirectory: true)
            .appendingPathComponent("automation.port")
    }

    func start(store: LibraryStore) {
        guard !started else { return }
        self.store = store
        started = true

        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            parameters.requiredLocalEndpoint = .hostPort(
                host: "127.0.0.1",
                port: NWEndpoint.Port(rawValue: 0)!
            )
            let listener = try NWListener(using: parameters)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                switch state {
                case .ready:
                    guard let port = listener?.port?.rawValue else { return }
                    self?.port = port
                    self?.writePortFile(port)
                    NSLog("IndexCenter automation listening on 127.0.0.1:%u", port)
                case .failed(let error):
                    NSLog("IndexCenter automation listener failed: %@", String(describing: error))
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            NSLog("IndexCenter automation could not start: %@", String(describing: error))
        }
    }

    private func writePortFile(_ port: UInt16) {
        let url = Self.portFileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? String(port).data(using: .utf8)?.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: - HTTP transport

    private struct HTTPRequest {
        let method: String
        let path: String
        let body: Data
    }

    private static let headerEndMarker = Data([13, 10, 13, 10])

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var next = buffer
            if let data { next.append(data) }

            if let request = self.parseRequest(next) {
                self.route(request, connection: connection)
            } else if error == nil, !isComplete, next.count < 2_000_000 {
                self.receive(connection, buffer: next)
            } else {
                self.sendJSON(connection, status: 400, payload: ["ok": false, "error": "Bad HTTP request"])
            }
        }
    }

    private func parseRequest(_ data: Data) -> HTTPRequest? {
        guard let separator = data.range(of: Self.headerEndMarker) else { return nil }
        guard let header = String(data: data[..<separator.lowerBound], encoding: .utf8) else { return nil }
        let lines = header.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }

        var contentLength = 0
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            if key == "content-length" {
                contentLength = Int(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }
        let bodyStart = separator.upperBound
        guard data.count >= bodyStart + contentLength else { return nil }
        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))

        var path = String(parts[1])
        if let question = path.firstIndex(of: "?") { path = String(path[..<question]) }
        return HTTPRequest(method: String(parts[0]).uppercased(), path: path, body: body)
    }

    private func route(_ request: HTTPRequest, connection: NWConnection) {
        guard let store else {
            sendJSON(connection, status: 503, payload: ["ok": false, "error": "IndexCenter store is not ready"])
            return
        }

        switch (request.method, request.path) {
        case ("GET", "/health"):
            sendJSON(connection, status: 200, payload: ["ok": true, "port": port ?? 0])

        case ("GET", "/schema"):
            sendJSON(connection, status: 200, payload: AutomationAPI.schema())

        case ("GET", "/state"):
            DispatchQueue.main.async { [weak self] in
                let payload = AutomationAPI.snapshot(store: store)
                self?.sendJSON(connection, status: 200, payload: payload)
            }

        case ("POST", "/command"):
            guard let object = try? JSONSerialization.jsonObject(with: request.body),
                  let command = object as? [String: Any] else {
                sendJSON(connection, status: 400, payload: ["ok": false, "error": "POST /command needs a JSON object"])
                return
            }
            DispatchQueue.main.async { [weak self] in
                let payload = AutomationAPI.execute(command, store: store)
                self?.sendJSON(connection, status: 200, payload: payload)
            }

        default:
            sendJSON(connection, status: 404, payload: [
                "ok": false,
                "error": "Unknown route. Use GET /state, GET /schema, or POST /command."
            ])
        }
    }

    private func sendJSON(_ connection: NWConnection, status: Int, payload: Any) {
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data("{}".utf8)
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 400: reason = "Bad Request"
        case 404: reason = "Not Found"
        case 500: reason = "Internal Server Error"
        case 503: reason = "Service Unavailable"
        default: reason = "Error"
        }
        let header = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        var reply = Data(header.utf8)
        reply.append(data)
        connection.send(content: reply, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

// MARK: - State snapshot and commands

enum AutomationAPI {
    private static let isoFormatter = ISO8601DateFormatter()

    static func schema() -> [String: Any] {
        [
            "ok": true,
            "description": "索引中心本地自动化接口。GET /state 读取当前页面全部状态；POST /command 执行动作。仅监听 127.0.0.1，端口见 ~/Library/Application Support/IndexCenter/automation.port。",
            "endpoints": [
                "GET /state": "当前页面状态 JSON（view/path/items/selected/overview/dialogs/preview/undo/stats）",
                "GET /schema": "接口与命令说明",
                "POST /command": "JSON 命令；返回 ok/message/error 以及执行后的 state"
            ],
            "commands": [
                ["action": "openOverview"],
                ["action": "openLocation", "location": "downloads | desktop | documents（也接受 下载/桌面/文稿）"],
                ["action": "openFolder", "id": "条目 id"],
                ["action": "goBack"],
                ["action": "search", "query": "搜索文字", "filter": "all | files | folders | media（可选）"],
                ["action": "clearSearch"],
                ["action": "sort", "sort": "name | modified | size"],
                ["action": "select", "id": "条目 id"],
                ["action": "clearSelection"],
                ["action": "preview", "show": "true | false（可选，省略则切换）"],
                ["action": "newFolder", "name": "新文件夹名", "parentId": "可选，默认当前文件夹"],
                ["action": "renameFolder", "id": "文件夹 id", "name": "新名称"],
                ["action": "move", "id": "条目 id", "destinationId": "目标普通文件夹 id"],
                ["action": "delete", "id": "条目 id", "confirm": true],
                ["action": "undoMove"],
                ["action": "refresh", "full": "true | false（可选，默认 false）"],
                ["action": "openExternal", "id": "条目 id"],
                ["action": "revealInFinder", "id": "条目 id"],
                ["action": "dismissDialogs"],
                ["action": "contentSearch", "query": "文档内容的自然语言描述"],
                ["action": "clearContentSearch"],
                ["action": "startContentIndex"],
                ["action": "setContentAutoUpdate", "enabled": "true | false"]
            ]
        ]
    }

    static func snapshot(store: LibraryStore) -> [String: Any] {
        let view: String
        let items: [IndexItem]
        if !store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            view = "search"
            items = store.searchResults
        } else {
            switch store.section {
            case .overview:
                view = "overview"
                items = []
            case .location:
                view = "browser"
                if let folder = store.currentFolder {
                    if folder.isRoot {
                        items = store.topLevelFolders(for: folder.location) + store.rootLevelFiles(for: folder.location)
                    } else {
                        items = store.childFolders(of: folder.id) + store.childFiles(of: folder.id)
                    }
                } else {
                    items = []
                }
            }
        }

        var state: [String: Any] = [
            "app": "索引中心",
            "generatedAt": isoFormatter.string(from: Date()),
            "view": view,
            "section": sectionName(store.section),
            "path": store.breadcrumbNodes().map(pathEntry),
            "currentFolderId": store.currentFolder?.id ?? NSNull(),
            "query": store.searchText,
            "searchFilter": store.searchFilter.rawValue,
            "searchTotal": store.searchTotalCount,
            "sort": store.sort.rawValue,
            "items": items.map { itemDict($0, store: store) },
            "selectedId": store.selectedID ?? NSNull(),
            "selected": store.selectedItem.map { itemDict($0, store: store) } ?? NSNull(),
            "preview": ["visible": QuickLookPreviewController.shared.isPanelVisible],
            "dialogs": dialogs(store),
            "lastMoveUndo": lastMoveUndo(store),
            "contentIndex": contentIndexState(),
            "contentSearch": contentSearchState(store: store),
            "stats": [
                "indexedNodes": store.nodes.count,
                "isScanning": store.isScanning,
                "cacheFootline": store.cacheFootline,
                "spotlightFootline": store.spotlightFootline
            ],
            "commands": schema()["commands"] ?? []
        ]

        if view == "overview" {
            state["overview"] = LocationID.allCases.map { overviewEntry($0, store: store) }
        }

        return state
    }

    private static func contentIndexState() -> [String: Any] {
        let content = ContentIndexStore.shared
        var index: [String: Any] = [
            "available": content.hasKey,
            "autoUpdate": content.autoUpdate,
            "model": ContentIndexStore.model,
            "isIndexing": content.isIndexing,
            "processedFiles": content.processedFiles,
            "totalFiles": content.totalFiles,
            "newFiles": content.newFiles,
            "changedFiles": content.changedFiles,
            "unchangedFiles": content.unchangedFiles,
            "removedFiles": content.removedFiles,
            "newEmbeddings": content.newEmbeddings,
            "emptyFiles": content.emptyFiles,
            "documentCount": content.documentCount,
            "chunkCount": content.chunkCount,
            "currentFile": content.currentFileName ?? NSNull(),
            "lastError": content.lastError ?? NSNull()
        ]
        index["lastIndexedAt"] = content.lastIndexedAt.map { isoFormatter.string(from: $0) } ?? NSNull()
        return index
    }

    private static func contentSearchState(store: LibraryStore) -> [String: Any] {
        let content = ContentIndexStore.shared
        let results: [[String: Any]] = content.searchResults.map { hit in
            var row: [String: Any] = [
                "fileId": hit.fileID,
                "score": hit.score,
                "snippet": hit.snippet
            ]
            if let item = store.nodes[hit.fileID] {
                row["file"] = itemDict(item, store: store)
            }
            return row
        }
        var search: [String: Any] = [
            "query": content.searchQuery,
            "isSearching": content.isSearching,
            "results": results
        ]
        search["error"] = content.searchError ?? NSNull()
        search["lastSearchAt"] = content.lastSearchAt.map { isoFormatter.string(from: $0) } ?? NSNull()
        return search
    }

    static func execute(_ command: [String: Any], store: LibraryStore) -> [String: Any] {
        let action = (command["action"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var ok = false
        var message = ""
        var errorMessage = ""

        func requireID() -> IndexItem? {
            if let id = command["id"] as? String, let item = store.nodes[id] { return item }
            errorMessage = "找不到对应的条目 id。"
            return nil
        }

        switch action {
        case "openOverview":
            store.openOverview()
            ok = true

        case "openLocation":
            let raw = command["location"] as? String ?? ""
            let target = ["downloads": LocationID.downloads, "下载": .downloads, "desktop": .desktop, "桌面": .desktop, "documents": .documents, "文稿": .documents][raw]
            if let target {
                store.openLocation(target)
                ok = true
            } else {
                errorMessage = "location 需要是 downloads / desktop / documents（或 下载/桌面/文稿）。"
            }

        case "openFolder":
            if let item = requireID() {
                if item.canBrowse {
                    store.openFolder(item)
                    ok = true
                } else {
                    errorMessage = "这个条目不是可进入的普通文件夹。"
                }
            }

        case "goBack":
            if store.path.count > 1 {
                store.goBack()
                ok = true
            } else {
                errorMessage = "已经在当前位置的最上层。"
            }

        case "search":
            let query = command["query"] as? String ?? ""
            if let raw = command["filter"] as? String {
                if let filter = SearchFilter(rawValue: raw) {
                    store.searchFilter = filter
                } else {
                    errorMessage = "filter 需要是 all / files / folders / media。"
                    break
                }
            }
            store.searchText = query
            ok = true

        case "clearSearch":
            store.clearSearch()
            ok = true

        case "sort":
            if let raw = command["sort"] as? String, let option = SortOption(rawValue: raw) {
                store.sort = option
                ok = true
            } else {
                errorMessage = "sort 需要是 name / modified / size。"
            }

        case "select":
            if let item = requireID() {
                store.selectItem(item)
                ok = true
            }

        case "clearSelection":
            store.selectedID = nil
            ok = true

        case "preview":
            if let show = command["show"] as? Bool {
                if show {
                    if store.selectedItem == nil {
                        errorMessage = "先选中一个项目，才能打开预览。"
                    } else {
                        QuickLookPreviewController.shared.showSelected()
                        ok = true
                    }
                } else {
                    QuickLookPreviewController.shared.closePreview()
                    ok = true
                }
            } else {
                if store.selectedItem == nil {
                    errorMessage = "先选中一个项目，才能打开预览。"
                } else {
                    QuickLookPreviewController.shared.toggle()
                    ok = true
                }
            }

        case "newFolder":
            let name = command["name"] as? String ?? ""
            let parentID = command["parentId"] as? String ?? store.currentFolder?.id
            if let parentID {
                if let issue = store.createFolder(named: name, in: parentID) {
                    errorMessage = issue
                } else {
                    ok = true
                }
            } else {
                errorMessage = "当前没有可创建文件夹的位置，请先进入一个文件夹。"
            }

        case "renameFolder":
            let id = command["id"] as? String ?? ""
            let name = command["name"] as? String ?? ""
            if let issue = store.renameFolder(id, to: name) {
                errorMessage = issue
            } else {
                ok = true
            }

        case "move":
            if let item = requireID() {
                if let destinationID = command["destinationId"] as? String, let destination = store.nodes[destinationID] {
                    ok = store.performMove(item, to: destination)
                    if !ok { errorMessage = store.operationError ?? "移动失败。" }
                } else {
                    errorMessage = "找不到 destinationId 对应的文件夹。"
                }
            }

        case "delete":
            if command["confirm"] as? Bool != true {
                errorMessage = "删除需要显式传 confirm: true。"
            } else if let item = requireID() {
                if store.moveItemToTrash(item) != nil {
                    ok = true
                } else {
                    errorMessage = store.operationError ?? "移到废纸篓失败。"
                }
            }

        case "undoMove":
            if store.lastMoveUndo == nil {
                errorMessage = "当前没有可以撤销的移动。"
            } else {
                store.undoLastMove()
                if let issue = store.operationError {
                    errorMessage = issue
                } else {
                    ok = true
                }
            }

        case "refresh":
            let full = command["full"] as? Bool ?? false
            if full { store.fullReload() } else { store.reload() }
            ok = true

        case "openExternal":
            if let item = requireID() {
                store.openExternal(item)
                ok = true
            }

        case "revealInFinder":
            if let item = requireID() {
                store.revealInFinder(item)
                ok = true
            }

        case "dismissDialogs":
            store.moveCandidate = nil
            store.deleteCandidate = nil
            store.namePrompt = nil
            store.operationError = nil
            store.spotlightNotice = nil
            ok = true

        case "contentSearch":
            let content = ContentIndexStore.shared
            content.searchQuery = command["query"] as? String ?? ""
            content.search()
            if !content.isSearching, let error = content.searchError {
                errorMessage = error
            } else {
                ok = true
            }

        case "clearContentSearch":
            ContentIndexStore.shared.clearSearch()
            ok = true

        case "startContentIndex":
            let content = ContentIndexStore.shared
            content.startUpdate()
            if !content.isIndexing, let error = content.lastError {
                errorMessage = error
            } else {
                ok = true
            }

        case "setContentAutoUpdate":
            if let enabled = command["enabled"] as? Bool {
                ContentIndexStore.shared.autoUpdate = enabled
                ok = true
            } else {
                errorMessage = "setContentAutoUpdate 需要布尔值 enabled。"
            }

        default:
            errorMessage = "未知 action。可先 GET /schema 查看全部命令。"
        }

        var response: [String: Any] = [
            "ok": ok,
            "message": ok ? (message.isEmpty ? "ok" : message) : (errorMessage.isEmpty ? "命令未完成。" : errorMessage),
            "state": snapshot(store: store)
        ]
        if !ok { response["error"] = errorMessage.isEmpty ? "命令未完成。" : errorMessage }
        return response
    }

    // MARK: - Snapshot helpers

    private static func sectionName(_ section: SidebarSection) -> String {
        switch section {
        case .overview: return "overview"
        case .location(let location): return location.rawValue
        }
    }

    private static func pathEntry(_ item: IndexItem) -> [String: Any] {
        [
            "id": item.id,
            "title": displayTitle(item),
            "url": item.url.path
        ]
    }

    private static func displayTitle(_ item: IndexItem) -> String {
        if item.isRoot { return item.location.label }
        return Curation.shared.meta(for: item).title
    }

    private static func itemDict(_ item: IndexItem, store: LibraryStore) -> [String: Any] {
        [
            "id": item.id,
            "title": displayTitle(item),
            "name": item.name,
            "kind": item.kind.rawValue,
            "kindLabel": item.kind.label,
            "location": item.location.rawValue,
            "relativePath": item.relPath,
            "url": item.url.path,
            "isDirectory": item.isDirectory,
            "isPackage": item.isPackage,
            "isCondensed": item.isCondensed,
            "isProtected": item.isProtected,
            "isRoot": item.isRoot,
            "fileCount": item.fileCount,
            "sizeBytes": item.sizeBytes,
            "modified": isoFormatter.string(from: item.modified),
            "summary": store.summary(for: item),
            "selected": store.selectedID == item.id,
            "canBrowse": item.canBrowse,
            "canModify": store.canModify(item),
            "canRename": store.canRenameFolder(item),
            "canCreateChildren": store.canCreateFolder(in: item)
        ]
    }

    private static func overviewEntry(_ location: LocationID, store: LibraryStore) -> [String: Any] {
        var entry: [String: Any] = [
            "location": location.rawValue,
            "label": location.label,
            "rootId": location.rootID
        ]
        if let message = store.errors[location] { entry["error"] = message }
        if let root = store.roots[location] {
            entry["count"] = root.fileCount
            entry["sizeBytes"] = root.sizeBytes
            entry["summary"] = store.summary(for: root)
            entry["folders"] = store.topLevelFolders(for: location).map { itemDict($0, store: store) }
        }
        return entry
    }

    private static func dialogs(_ store: LibraryStore) -> [String: Any] {
        var result: [String: Any] = [
            "movePickerOpen": store.moveCandidate != nil,
            "deleteConfirmOpen": store.deleteCandidate != nil
        ]
        if let prompt = store.namePrompt {
            var mode: [String: Any] = [:]
            switch prompt.mode {
            case .create(let parentID): mode = ["kind": "create", "parentId": parentID]
            case .rename(let itemID): mode = ["kind": "rename", "itemId": itemID]
            }
            mode["initialName"] = prompt.initialName
            result["namePrompt"] = mode
        } else {
            result["namePrompt"] = NSNull()
        }
        result["operationError"] = store.operationError ?? NSNull()
        result["spotlightNotice"] = store.spotlightNotice ?? NSNull()
        return result
    }

    private static func lastMoveUndo(_ store: LibraryStore) -> Any {
        guard let record = store.lastMoveUndo else { return NSNull() }
        return [
            "itemName": record.itemName,
            "originalURL": record.originalURL.path,
            "movedURL": record.movedURL.path,
            "originalParentId": record.originalParentID,
            "destinationId": record.destinationID
        ]
    }
}
