import Foundation
import Combine

final class ContentIndexStore: ObservableObject {
    static let shared = ContentIndexStore()
    static let model = OhMyGPTEmbeddingClient.defaultModel
    static let baseURL = OhMyGPTEmbeddingClient.defaultBaseURL
    static let autoUpdateDefaultsKey = "IndexCenter.ContentIndex.autoUpdate.v1"

    static var databasePath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/IndexCenter", isDirectory: true)
            .appendingPathComponent("content-index.sqlite").path
    }

    @Published private(set) var hasKey: Bool = false
    @Published var autoUpdate: Bool {
        didSet {
            guard autoUpdate != oldValue else { return }
            UserDefaults.standard.set(autoUpdate, forKey: Self.autoUpdateDefaultsKey)
            if autoUpdate, hasKey, !isIndexing {
                scheduleUpdate(after: 0.2)
            }
        }
    }

    @Published private(set) var isIndexing = false
    @Published private(set) var processedFiles = 0
    @Published private(set) var totalFiles = 0
    @Published private(set) var newFiles = 0
    @Published private(set) var changedFiles = 0
    @Published private(set) var unchangedFiles = 0
    @Published private(set) var removedFiles = 0
    @Published private(set) var newEmbeddings = 0
    @Published private(set) var reusedChunks = 0
    @Published private(set) var emptyFiles = 0
    @Published private(set) var documentCount = 0
    @Published private(set) var chunkCount = 0
    @Published private(set) var lastIndexedAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var currentFileName: String?

    @Published var searchQuery = ""
    @Published private(set) var searchResults: [ContentSearchHit] = []
    @Published private(set) var isSearching = false
    @Published private(set) var searchError: String?
    @Published private(set) var lastSearchAt: Date?

    private weak var library: LibraryStore?
    private var refreshSubscription: AnyCancellable?
    private var scheduledUpdate: DispatchWorkItem?
    private var indexingTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var needsUpdateAfterCurrent = false

    private init() {
        if ProcessInfo.processInfo.environment["INDEXCENTER_DISABLE_CLOUD"] == "1" {
            self.hasKey = false
            self.autoUpdate = false
            return
        }
        self.hasKey = OhMyGPTKeychain.loadAPIKey() != nil
        self.autoUpdate = UserDefaults.standard.bool(forKey: Self.autoUpdateDefaultsKey)
        if let database = try? ContentIndexDatabase(path: Self.databasePath) {
            if let stats = try? database.stats() {
                documentCount = stats.documents
                chunkCount = stats.chunks
                lastIndexedAt = stats.lastIndexedAt
            }
        }
    }

    func attach(to library: LibraryStore) {
        guard self.library == nil else { return }
        self.library = library
        refreshSubscription = library.$refreshToken
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.libraryDidRefresh()
            }
        if library.scannedAt != nil, !library.isScanning {
            libraryDidRefresh()
        }
    }

    private func libraryDidRefresh() {
        guard autoUpdate, hasKey else { return }
        if isIndexing {
            needsUpdateAfterCurrent = true
            return
        }
        scheduleUpdate(after: 0.7)
    }

    private func scheduleUpdate(after delay: TimeInterval) {
        scheduledUpdate?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.startUpdate()
        }
        scheduledUpdate = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    @discardableResult
    func saveAPIKey(_ rawKey: String) -> Bool {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, OhMyGPTKeychain.saveAPIKey(key) else { return false }
        hasKey = true
        if autoUpdate { scheduleUpdate(after: 0.2) }
        return true
    }

    @discardableResult
    func deleteAPIKey() -> Bool {
        guard OhMyGPTKeychain.deleteAPIKey() else { return false }
        hasKey = false
        scheduledUpdate?.cancel()
        lastError = nil
        return true
    }

    /// Starts a manual incremental update. Only changed/new eligible documents
    /// are extracted or sent to the embedding API.
    func startUpdate() {
        guard !isIndexing else { return }
        guard let library else { return }
        guard let apiKey = OhMyGPTKeychain.loadAPIKey() else {
            hasKey = false
            lastError = "请先把 OhMyGPT API Key 保存到本机钥匙串。"
            return
        }
        if !hasKey { hasKey = true }
        let candidates = ContentExtractor.candidates(from: library.allIDs, nodes: library.nodes)
        scheduledUpdate?.cancel()
        isIndexing = true
        totalFiles = candidates.count
        processedFiles = 0
        newFiles = 0
        changedFiles = 0
        unchangedFiles = 0
        removedFiles = 0
        newEmbeddings = 0
        reusedChunks = 0
        emptyFiles = 0
        currentFileName = nil
        lastError = nil
        needsUpdateAfterCurrent = false
        if !autoUpdate {
            UserDefaults.standard.set(true, forKey: Self.autoUpdateDefaultsKey)
            autoUpdate = true
        }

        let model = Self.model
        let baseURL = Self.baseURL
        let databasePath = Self.databasePath
        let client = OhMyGPTEmbeddingClient()
        let task = Task.detached(priority: .utility) { [weak self] in
            do {
                let summary = try await ContentIndexEngine.update(
                    candidates: candidates,
                    databasePath: databasePath,
                    model: model,
                    extractorVersion: ContentExtractor.version,
                    embed: { texts in
                        try await client.embed(
                            texts: texts,
                            apiKey: apiKey,
                            model: model,
                            baseURL: baseURL
                        )
                    },
                    progress: { [weak self] progress in
                        await MainActor.run {
                            self?.apply(progress)
                        }
                    }
                )
                await MainActor.run {
                    self?.finish(summary)
                }
            } catch {
                await MainActor.run {
                    self?.finish(error)
                }
            }
        }
        indexingTask = task
    }

    private func apply(_ progress: ContentUpdateProgress) {
        totalFiles = progress.totalFiles
        processedFiles = progress.processedFiles
        newFiles = progress.newFiles
        changedFiles = progress.changedFiles
        unchangedFiles = progress.unchangedFiles
        removedFiles = progress.removedFiles
        newEmbeddings = progress.newEmbeddings
        reusedChunks = progress.reusedChunks
        currentFileName = progress.currentName
    }

    private func finish(_ summary: ContentUpdateSummary) {
        isIndexing = false
        totalFiles = summary.totalFiles
        processedFiles = summary.totalFiles
        newFiles = summary.newFiles
        changedFiles = summary.changedFiles
        unchangedFiles = summary.unchangedFiles
        removedFiles = summary.removedFiles
        newEmbeddings = summary.newEmbeddings
        reusedChunks = summary.reusedChunks
        emptyFiles = summary.emptyFiles
        documentCount = summary.documentCount
        chunkCount = summary.chunkCount
        lastIndexedAt = Date()
        currentFileName = nil
        if !summary.failedFiles.isEmpty {
            lastError = "有 \(summary.failedFiles.count) 个文件无法抽取正文或建立向量，已跳过：\(summary.failedFiles.prefix(3).joined(separator: "、"))。"
        } else {
            lastError = nil
        }
        if needsUpdateAfterCurrent, autoUpdate {
            needsUpdateAfterCurrent = false
            scheduleUpdate(after: 0.1)
        }
    }

    private func finish(_ error: Error) {
        isIndexing = false
        currentFileName = nil
        if error is CancellationError {
            lastError = nil
        } else {
            lastError = error.localizedDescription
        }
    }

    func search() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        searchQuery = query
        searchTask?.cancel()
        searchError = nil
        guard !query.isEmpty else {
            searchResults = []
            isSearching = false
            return
        }
        guard let apiKey = OhMyGPTKeychain.loadAPIKey() else {
            hasKey = false
            searchResults = []
            isSearching = false
            searchError = "请先保存 OhMyGPT API Key。"
            return
        }
        if documentCount == 0 {
            searchResults = []
            isSearching = false
            searchError = "还没有内容索引，请先建立索引。"
            return
        }

        isSearching = true
        searchResults = []
        let model = Self.model
        let baseURL = Self.baseURL
        let databasePath = Self.databasePath
        let client = OhMyGPTEmbeddingClient()
        let task = Task { [weak self] in
            do {
                let vectors = try await client.embed(
                    texts: [query],
                    apiKey: apiKey,
                    model: model,
                    baseURL: baseURL
                )
                guard let vector = vectors.first else { throw EmbeddingError.emptyVector }
                let hits = try await Task.detached(priority: .userInitiated) {
                    try ContentSearchEngine.search(
                        queryVector: vector,
                        query: query,
                        model: model,
                        databasePath: databasePath
                    )
                }.value
                await MainActor.run {
                    guard let self, self.searchQuery == query else { return }
                    self.searchResults = hits
                    self.isSearching = false
                    self.lastSearchAt = Date()
                }
            } catch {
                await MainActor.run {
                    guard let self, self.searchQuery == query else { return }
                    self.isSearching = false
                    self.searchError = error.localizedDescription
                }
            }
        }
        searchTask = task
    }

    func clearSearch() {
        searchTask?.cancel()
        searchQuery = ""
        searchResults = []
        searchError = nil
        isSearching = false
    }
}
