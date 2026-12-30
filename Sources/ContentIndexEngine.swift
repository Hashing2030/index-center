import Foundation

struct ContentUpdateProgress: Sendable {
    let totalFiles: Int
    let processedFiles: Int
    let newFiles: Int
    let changedFiles: Int
    let unchangedFiles: Int
    let removedFiles: Int
    let newEmbeddings: Int
    let reusedChunks: Int
    let currentName: String?
}

struct ContentUpdateSummary: Sendable {
    let totalFiles: Int
    let newFiles: Int
    let changedFiles: Int
    let unchangedFiles: Int
    let removedFiles: Int
    let newEmbeddings: Int
    let reusedChunks: Int
    let emptyFiles: Int
    let failedFiles: [String]
    let documentCount: Int
    let chunkCount: Int
}

enum ContentIndexEngine {
    static func update(
        candidates: [IndexItem],
        databasePath: String,
        model: String,
        extractorVersion: Int,
        embed: @escaping ([String]) async throws -> [[Float]],
        progress: @escaping (ContentUpdateProgress) async -> Void
    ) async throws -> ContentUpdateSummary {
        let database = try ContentIndexDatabase(path: databasePath)
        var existing = try database.allFiles()
        let candidateIDs = Set(candidates.map(\.id))
        var removedFiles = 0
        for id in Array(existing.keys) where !candidateIDs.contains(id) {
            try database.deleteFile(id: id)
            existing.removeValue(forKey: id)
            removedFiles += 1
        }

        var vectorCache = try database.loadEmbeddings(model: model)
        var newFiles = 0
        var changedFiles = 0
        var unchangedFiles = 0
        var newEmbeddings = 0
        var reusedChunks = 0
        var emptyFiles = 0
        var failedFiles: [String] = []
        let sortedCandidates = candidates.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }

        func progressSnapshot(processed: Int, current: String?) -> ContentUpdateProgress {
            ContentUpdateProgress(
                totalFiles: sortedCandidates.count,
                processedFiles: processed,
                newFiles: newFiles,
                changedFiles: changedFiles,
                unchangedFiles: unchangedFiles,
                removedFiles: removedFiles,
                newEmbeddings: newEmbeddings,
                reusedChunks: reusedChunks,
                currentName: current
            )
        }

        await progress(progressSnapshot(processed: 0, current: nil))

        for (offset, item) in sortedCandidates.enumerated() {
            if Task.isCancelled { throw CancellationError() }
            let wasKnown = existing[item.id] != nil
            let modified = item.modified.timeIntervalSince1970
            let now = Date().timeIntervalSince1970

            do {
                if let record = existing[item.id],
                   record.extractorVersion == extractorVersion,
                   record.model == model,
                   record.size == item.sizeBytes,
                   abs(record.modified - modified) < 0.001 {
                    unchangedFiles += 1
                    await progress(progressSnapshot(processed: offset + 1, current: item.name))
                    continue
                }

                let fileHash = try Hashing.sha256(fileAt: item.url)

                // A touch/open changes mtime at most; content hash matching means
                // the extracted text and every vector can be kept.
                if let old = existing[item.id],
                   old.extractorVersion == extractorVersion,
                   old.model == model,
                   old.contentHash == fileHash {
                    try database.updateStat(id: item.id, size: item.sizeBytes, modified: modified, indexedAt: now)
                    existing[item.id] = ContentFileRecord(
                        id: item.id,
                        contentHash: fileHash,
                        size: item.sizeBytes,
                        modified: modified,
                        extractorVersion: extractorVersion,
                        model: model,
                        chunkCount: old.chunkCount,
                        indexedAt: now
                    )
                    unchangedFiles += 1
                    await progress(progressSnapshot(processed: offset + 1, current: item.name))
                    continue
                }

                // Rename/move produces a new id. If the same bytes were already
                // extracted anywhere, copy the text chunks and only fill missing
                // vectors from the local cache.
                var reusedChunksForFile: [StoredContentChunk]? = nil
                if let source = existing.values.first(where: {
                    $0.id != item.id
                        && $0.contentHash == fileHash
                        && $0.extractorVersion == extractorVersion
                        && $0.model == model
                }) {
                    let sourceChunks = try database.chunks(for: source.id)
                    if !sourceChunks.isEmpty { reusedChunksForFile = sourceChunks }
                }

                let chunks: [StoredContentChunk]
                if let reusedChunksForFile {
                    chunks = reusedChunksForFile
                } else {
                    let text = try ContentExtractor.extract(url: item.url, kind: item.kind)
                    let extractedChunks = text.map { ContentChunker.chunks(from: $0) } ?? []
                    chunks = extractedChunks.map { StoredContentChunk(index: $0.index, hash: $0.hash, text: $0.text) }
                    if chunks.isEmpty { emptyFiles += 1 }
                }

                // Embed only chunk hashes missing from the cache. This is also
                // what keeps a small edit from re-embedding unchanged paragraphs.
                for chunk in chunks {
                    if vectorCache[chunk.hash] != nil {
                        reusedChunks += 1
                    }
                }
                // Build the unique missing list in first-seen order.
                var seenMissing: Set<String> = []
                var missingChunks: [(hash: String, text: String)] = []
                for chunk in chunks where vectorCache[chunk.hash] == nil {
                    if seenMissing.insert(chunk.hash).inserted {
                        missingChunks.append((chunk.hash, chunk.text))
                    }
                }

                let batchSize = 8
                var cursor = 0
                while cursor < missingChunks.count {
                    if Task.isCancelled { throw CancellationError() }
                    let end = min(cursor + batchSize, missingChunks.count)
                    let batch = Array(missingChunks[cursor..<end])
                    let vectors = try await embed(batch.map(\.text))
                    guard vectors.count == batch.count else {
                        throw EmbeddingError.countMismatch
                    }
                    for (index, itemToSave) in batch.enumerated() {
                        let vector = vectors[index]
                        guard !vector.isEmpty else { throw EmbeddingError.emptyVector }
                        vectorCache[itemToSave.hash] = vector
                        try database.saveEmbedding(model: model, hash: itemToSave.hash, vector: vector)
                        newEmbeddings += 1
                    }
                    cursor = end
                }

                let record = ContentFileRecord(
                    id: item.id,
                    contentHash: fileHash,
                    size: item.sizeBytes,
                    modified: modified,
                    extractorVersion: extractorVersion,
                    model: model,
                    chunkCount: chunks.count,
                    indexedAt: now
                )
                try database.replaceFile(record, chunks: chunks)
                existing[item.id] = record
                if wasKnown { changedFiles += 1 } else { newFiles += 1 }
            } catch let error as OhMyGPTEmbeddingClient.ClientError {
                throw error
            } catch let error as EmbeddingError {
                throw error
            } catch let error as URLError {
                throw error
            } catch let error as ContentDatabaseError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failedFiles.append(item.name)
                NSLog("IndexCenter content index skipped %@: %@", item.name, String(describing: error))
            }

            await progress(progressSnapshot(processed: offset + 1, current: item.name))
        }

        let stats = try database.stats()
        return ContentUpdateSummary(
            totalFiles: sortedCandidates.count,
            newFiles: newFiles,
            changedFiles: changedFiles,
            unchangedFiles: unchangedFiles,
            removedFiles: removedFiles,
            newEmbeddings: newEmbeddings,
            reusedChunks: reusedChunks,
            emptyFiles: emptyFiles,
            failedFiles: failedFiles,
            documentCount: stats.documents,
            chunkCount: stats.chunks
        )
    }
}

enum EmbeddingError: LocalizedError {
    case countMismatch
    case emptyVector

    var errorDescription: String? {
        switch self {
        case .countMismatch: return "云端返回的向量数量与请求不一致。"
        case .emptyVector: return "云端返回了空向量。"
        }
    }
}

struct ContentSearchHit: Identifiable, Hashable {
    let fileID: String
    let snippet: String
    let score: Double
    var id: String { fileID }
}

enum ContentSearchEngine {
    static func search(
        queryVector: [Float],
        query: String,
        model: String,
        databasePath: String
    ) throws -> [ContentSearchHit] {
        let database = try ContentIndexDatabase(path: databasePath)
        let rows = try database.loadChunkVectors(model: model)
        var best: [String: ContentSearchHit] = [:]
        for row in rows {
            let score = cosine(queryVector, row.vector)
            if let previous = best[row.fileID], previous.score >= score { continue }
            best[row.fileID] = ContentSearchHit(
                fileID: row.fileID,
                snippet: makeSnippet(row.text, query: query),
                score: score
            )
        }
        return Array(best.values.sorted { $0.score > $1.score }.prefix(24))
    }

    private static func cosine(_ lhs: [Float], _ rhs: [Float]) -> Double {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return -1 }
        var dot: Float = 0
        var leftNorm: Float = 0
        var rightNorm: Float = 0
        for index in 0..<lhs.count {
            dot += lhs[index] * rhs[index]
            leftNorm += lhs[index] * lhs[index]
            rightNorm += rhs[index] * rhs[index]
        }
        let denominator = sqrt(leftNorm) * sqrt(rightNorm)
        guard denominator > 0 else { return -1 }
        return Double(dot / denominator)
    }

    private static func makeSnippet(_ text: String, query: String, limit: Int = 240) -> String {
        let collapsed = text.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return collapsed.count > limit ? String(collapsed.prefix(limit)) + "…" : collapsed
    }
}
