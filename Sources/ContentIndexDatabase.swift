import Foundation
import SQLite3

struct ContentFileRecord {
    let id: String
    let contentHash: String
    let size: Int64
    let modified: Double
    let extractorVersion: Int
    let model: String
    let chunkCount: Int
    let indexedAt: Double
}

struct StoredContentChunk {
    let index: Int
    let hash: String
    let text: String
}

struct StoredChunkVector {
    let fileID: String
    let text: String
    let vector: [Float]
}

enum ContentDatabaseError: LocalizedError {
    case open(String)
    case sqlite(String)

    var errorDescription: String? {
        switch self {
        case .open(let message): return "无法打开内容索引数据库：\(message)"
        case .sqlite(let message): return "内容索引数据库错误：\(message)"
        }
    }
}

final class ContentIndexDatabase {
    private var handle: OpaquePointer?

    init(path: String) throws {
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let code = sqlite3_open_v2(path, &db, flags, nil)
        guard code == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "sqlite open failed"
            if let db { sqlite3_close(db) }
            throw ContentDatabaseError.open(message)
        }
        handle = db
        sqlite3_exec(db, "PRAGMA journal_mode=WAL", nil, nil, nil)
        sqlite3_exec(db, "PRAGMA synchronous=NORMAL", nil, nil, nil)
        sqlite3_exec(db, "PRAGMA busy_timeout=5000", nil, nil, nil)
        try migrate()
    }

    deinit {
        if let handle { sqlite3_close(handle) }
    }

    private func migrate() throws {
        try execute("""
            CREATE TABLE IF NOT EXISTS files (
                id TEXT PRIMARY KEY NOT NULL,
                content_hash TEXT NOT NULL,
                size INTEGER NOT NULL,
                modified REAL NOT NULL,
                extractor_version INTEGER NOT NULL,
                model TEXT NOT NULL,
                chunk_count INTEGER NOT NULL,
                indexed_at REAL NOT NULL
            )
            """)
        try execute("CREATE INDEX IF NOT EXISTS idx_files_hash ON files(content_hash)")
        try execute("""
            CREATE TABLE IF NOT EXISTS chunks (
                file_id TEXT NOT NULL,
                idx INTEGER NOT NULL,
                chunk_hash TEXT NOT NULL,
                text TEXT NOT NULL,
                PRIMARY KEY (file_id, idx)
            )
            """)
        try execute("CREATE INDEX IF NOT EXISTS idx_chunks_hash ON chunks(chunk_hash)")
        try execute("""
            CREATE TABLE IF NOT EXISTS embeddings (
                model TEXT NOT NULL,
                chunk_hash TEXT NOT NULL,
                dimension INTEGER NOT NULL,
                vector BLOB NOT NULL,
                PRIMARY KEY (model, chunk_hash)
            )
            """)
    }

    private func errorMessage() -> String {
        guard let handle else { return "database closed" }
        return String(cString: sqlite3_errmsg(handle))
    }

    func execute(_ sql: String, _ bind: ((OpaquePointer) -> Void)? = nil) throws {
        guard let handle else { throw ContentDatabaseError.sqlite("database closed") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw ContentDatabaseError.sqlite(errorMessage())
        }
        defer { sqlite3_finalize(statement) }
        bind?(statement)
        let code = sqlite3_step(statement)
        guard code == SQLITE_DONE else {
            throw ContentDatabaseError.sqlite("\(errorMessage()) [\(sql.prefix(80))]")
        }
    }

    private func query<T>(_ sql: String, _ bind: ((OpaquePointer) -> Void)? = nil, _ read: (OpaquePointer) -> T) throws -> [T] {
        guard let handle else { throw ContentDatabaseError.sqlite("database closed") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw ContentDatabaseError.sqlite(errorMessage())
        }
        defer { sqlite3_finalize(statement) }
        bind?(statement)
        var rows: [T] = []
        while true {
            let code = sqlite3_step(statement)
            if code == SQLITE_ROW {
                rows.append(read(statement))
            } else if code == SQLITE_DONE {
                break
            } else {
                throw ContentDatabaseError.sqlite(errorMessage())
            }
        }
        return rows
    }

    private func bindText(_ statement: OpaquePointer, _ index: Int32, _ value: String) {
        sqlite3_bind_text(statement, index, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }

    private func columnText(_ statement: OpaquePointer, _ index: Int32) -> String {
        guard let pointer = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: pointer)
    }

    func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func allFiles() throws -> [String: ContentFileRecord] {
        let rows = try query("SELECT id, content_hash, size, modified, extractor_version, model, chunk_count, indexed_at FROM files") { row in
            ContentFileRecord(
                id: self.columnText(row, 0),
                contentHash: self.columnText(row, 1),
                size: sqlite3_column_int64(row, 2),
                modified: sqlite3_column_double(row, 3),
                extractorVersion: Int(sqlite3_column_int64(row, 4)),
                model: self.columnText(row, 5),
                chunkCount: Int(sqlite3_column_int64(row, 6)),
                indexedAt: sqlite3_column_double(row, 7)
            )
        }
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
    }

    func chunks(for fileID: String) throws -> [StoredContentChunk] {
        try query("SELECT idx, chunk_hash, text FROM chunks WHERE file_id = ? ORDER BY idx", { statement in
            self.bindText(statement, 1, fileID)
        }, { row in
            StoredContentChunk(
                index: Int(sqlite3_column_int64(row, 0)),
                hash: self.columnText(row, 1),
                text: self.columnText(row, 2)
            )
        })
    }

    func replaceFile(_ record: ContentFileRecord, chunks: [StoredContentChunk]) throws {
        try transaction {
            try self.execute(
                "INSERT OR REPLACE INTO files (id, content_hash, size, modified, extractor_version, model, chunk_count, indexed_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)"
            ) { statement in
                self.bindText(statement, 1, record.id)
                self.bindText(statement, 2, record.contentHash)
                sqlite3_bind_int64(statement, 3, record.size)
                sqlite3_bind_double(statement, 4, record.modified)
                sqlite3_bind_int64(statement, 5, Int64(record.extractorVersion))
                self.bindText(statement, 6, record.model)
                sqlite3_bind_int64(statement, 7, Int64(record.chunkCount))
                sqlite3_bind_double(statement, 8, record.indexedAt)
            }
            try self.execute("DELETE FROM chunks WHERE file_id = ?") { statement in
                self.bindText(statement, 1, record.id)
            }
            for chunk in chunks {
                try self.execute("INSERT INTO chunks (file_id, idx, chunk_hash, text) VALUES (?, ?, ?, ?)") { statement in
                    self.bindText(statement, 1, record.id)
                    sqlite3_bind_int64(statement, 2, Int64(chunk.index))
                    self.bindText(statement, 3, chunk.hash)
                    self.bindText(statement, 4, chunk.text)
                }
            }
        }
    }

    func updateStat(id: String, size: Int64, modified: Double, indexedAt: Double) throws {
        try execute("UPDATE files SET size = ?, modified = ?, indexed_at = ? WHERE id = ?") { statement in
            sqlite3_bind_int64(statement, 1, size)
            sqlite3_bind_double(statement, 2, modified)
            sqlite3_bind_double(statement, 3, indexedAt)
            self.bindText(statement, 4, id)
        }
    }

    func deleteFile(id: String) throws {
        try transaction {
            try self.execute("DELETE FROM chunks WHERE file_id = ?") { statement in
                self.bindText(statement, 1, id)
            }
            try self.execute("DELETE FROM files WHERE id = ?") { statement in
                self.bindText(statement, 1, id)
            }
        }
    }

    func loadEmbeddings(model: String) throws -> [String: [Float]] {
        var result: [String: [Float]] = [:]
        let rows = try query("SELECT chunk_hash, dimension, vector FROM embeddings WHERE model = ?", { statement in
            self.bindText(statement, 1, model)
        }, { row -> (String, [Float]) in
            let hash = self.columnText(row, 0)
            let dimension = Int(sqlite3_column_int64(row, 1))
            let count = Int(sqlite3_column_bytes(row, 2))
            guard dimension > 0, count == dimension * MemoryLayout<Float>.size,
                  let bytes = sqlite3_column_blob(row, 2) else {
                return (hash, [])
            }
            let data = Data(bytes: bytes, count: count)
            let vector = data.withUnsafeBytes { raw -> [Float] in
                Array(raw.bindMemory(to: Float.self))
            }
            return (hash, vector)
        })
        for (hash, vector) in rows where !vector.isEmpty { result[hash] = vector }
        return result
    }

    func saveEmbedding(model: String, hash: String, vector: [Float]) throws {
        let data = vector.withUnsafeBufferPointer { Data(buffer: $0) }
        try execute("INSERT OR REPLACE INTO embeddings (model, chunk_hash, dimension, vector) VALUES (?, ?, ?, ?)") { statement in
            self.bindText(statement, 1, model)
            self.bindText(statement, 2, hash)
            sqlite3_bind_int64(statement, 3, Int64(vector.count))
            data.withUnsafeBytes { raw in
                _ = sqlite3_bind_blob(statement, 4, raw.baseAddress, Int32(data.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
        }
    }

    func loadChunkVectors(model: String) throws -> [StoredChunkVector] {
        try query("""
            SELECT c.file_id, c.text, e.dimension, e.vector
            FROM chunks c
            JOIN embeddings e ON e.chunk_hash = c.chunk_hash AND e.model = ?
            ORDER BY c.file_id, c.idx
            """, { statement in
            self.bindText(statement, 1, model)
        }, { row in
            let fileID = self.columnText(row, 0)
            let text = self.columnText(row, 1)
            let dimension = Int(sqlite3_column_int64(row, 2))
            let byteCount = Int(sqlite3_column_bytes(row, 3))
            guard let bytes = sqlite3_column_blob(row, 3),
                  dimension > 0, byteCount == dimension * MemoryLayout<Float>.size else {
                return StoredChunkVector(fileID: fileID, text: text, vector: [])
            }
            let data = Data(bytes: bytes, count: byteCount)
            let vector = data.withUnsafeBytes { raw -> [Float] in Array(raw.bindMemory(to: Float.self)) }
            return StoredChunkVector(fileID: fileID, text: text, vector: vector)
        }).filter { !$0.vector.isEmpty }
    }

    func stats() throws -> (documents: Int, chunks: Int, lastIndexedAt: Date?) {
        let documentCount = try query("SELECT COUNT(*) FROM files WHERE chunk_count > 0") { row in Int(sqlite3_column_int64(row, 0)) }.first ?? 0
        let chunkCount = try query("SELECT COUNT(*) FROM chunks") { row in Int(sqlite3_column_int64(row, 0)) }.first ?? 0
        let last = try query("SELECT MAX(indexed_at) FROM files") { row -> Double in
            sqlite3_column_type(row, 0) == SQLITE_NULL ? 0 : sqlite3_column_double(row, 0)
        }.first ?? 0
        return (documentCount, chunkCount, last > 0 ? Date(timeIntervalSince1970: last) : nil)
    }
}
