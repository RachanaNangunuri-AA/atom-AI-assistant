
//  offline-capabilty-coreML
//
//  Created by Sai Durga, Gudivada on 02/02/26


import Foundation
import SQLite3

let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct VectorRecord {
    let id: Int
    let pdfName: String
    let page: Int          // 1-based
    let chunkIndex: Int
    let text: String
    let embedding: [Float]
}

final class SQLiteVectorStore {

    static let shared = SQLiteVectorStore()
    private var db: OpaquePointer?

    init() {
        openDB()
        migrateIfNeeded()
        createIndexes()
    }

    deinit {
        if db != nil { sqlite3_close(db) }
    }

    // MARK: - DB Open

    private func openDB() {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VectorStore.sqlite")

        let rc = sqlite3_open(url.path, &db)
        if rc != SQLITE_OK {
            print("sqlite3_open failed:", rc)
        }
    }

    // MARK: - Migration

    private func migrateIfNeeded() {
        // If table doesn't exist -> create fresh
        let tableExists = exists(sql: "SELECT name FROM sqlite_master WHERE type='table' AND name='vectors';")
        if !tableExists {
            createFreshTable()
            return
        }

        // If old schema exists -> drop & recreate
        let cols = tableColumns("vectors")
        let hasNewSchema = cols.contains("pdfName") && cols.contains("page") && cols.contains("chunkIndex")

        if !hasNewSchema {
            print("Old vectors schema detected. Recreating vectors table...")
            sqlite3_exec(db, "DROP TABLE IF EXISTS vectors;", nil, nil, nil)
            createFreshTable()
        } else {
            // Ensure any missing NOT NULL columns are not an issue (already good)
            // No-op
        }
    }

    private func createFreshTable() {
        let sql = """
        CREATE TABLE IF NOT EXISTS vectors (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            pdfName TEXT NOT NULL,
            page INTEGER NOT NULL,
            chunkIndex INTEGER NOT NULL,
            text TEXT NOT NULL,
            embedding BLOB NOT NULL
        );
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func createIndexes() {
        // Index helpful for stitching page+1 queries
        let sql = "CREATE INDEX IF NOT EXISTS idx_vectors_doc ON vectors(pdfName, page, chunkIndex);"
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func exists(sql: String) -> Bool {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    private func tableColumns(_ table: String) -> Set<String> {
        var cols = Set<String>()
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "PRAGMA table_info(\(table));", -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }

        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cName = sqlite3_column_text(stmt, 1) {
                cols.insert(String(cString: cName))
            }
        }
        return cols
    }

    // MARK: - Public APIs

    func clearAll() {
        sqlite3_exec(db, "DELETE FROM vectors;", nil, nil, nil)
        sqlite3_exec(db, "DELETE FROM sqlite_sequence WHERE name='vectors';", nil, nil, nil)
    }

    func insert(pdfName: String, page: Int, chunkIndex: Int, text: String, embedding: [Float]) {
        let sql = "INSERT INTO vectors (pdfName, page, chunkIndex, text, embedding) VALUES (?, ?, ?, ?, ?)"
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, sql, -1, &stmt, nil)

        sqlite3_bind_text(stmt, 1, pdfName, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int(stmt, 2, Int32(page))
        sqlite3_bind_int(stmt, 3, Int32(chunkIndex))
        sqlite3_bind_text(stmt, 4, text, -1, SQLITE_TRANSIENT)

        embedding.withUnsafeBytes { buffer in
            sqlite3_bind_blob(stmt, 5, buffer.baseAddress, Int32(buffer.count), SQLITE_TRANSIENT)
        }

        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
    }

    func fetchAllWithMeta() -> [VectorRecord] {
        var result: [VectorRecord] = []
        let sql = "SELECT id, pdfName, page, chunkIndex, text, embedding FROM vectors"

        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, sql, -1, &stmt, nil)

        while sqlite3_step(stmt) == SQLITE_ROW {
            guard
                let pdfNameC = sqlite3_column_text(stmt, 1),
                let textC = sqlite3_column_text(stmt, 4)
            else { continue }

            let id = Int(sqlite3_column_int(stmt, 0))
            let pdfName = String(cString: pdfNameC)
            let page = Int(sqlite3_column_int(stmt, 2))
            let chunkIndex = Int(sqlite3_column_int(stmt, 3))
            let text = String(cString: textC)

            let blob = sqlite3_column_blob(stmt, 5)
            let size = sqlite3_column_bytes(stmt, 5)
            let count = Int(size) / MemoryLayout<Float>.size

            guard let blob else { continue }
            let buffer = blob.bindMemory(to: Float.self, capacity: count)
            let embedding = Array(UnsafeBufferPointer(start: buffer, count: count))

            result.append(VectorRecord(
                id: id,
                pdfName: pdfName,
                page: page,
                chunkIndex: chunkIndex,
                text: text,
                embedding: embedding
            ))
        }

        sqlite3_finalize(stmt)
        return result
    }

    // Used by SemanticSearch to stitch the next page when steps continue.
    func fetchFirstChunk(pdfName: String, page: Int) -> VectorRecord? {
        let sql = """
        SELECT id, pdfName, page, chunkIndex, text, embedding
        FROM vectors
        WHERE pdfName = ? AND page = ?
        ORDER BY chunkIndex ASC
        LIMIT 1
        """

        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        sqlite3_bind_text(stmt, 1, pdfName, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int(stmt, 2, Int32(page))

        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }

        guard
            let pdfNameC = sqlite3_column_text(stmt, 1),
            let textC = sqlite3_column_text(stmt, 4)
        else { return nil }

        let id = Int(sqlite3_column_int(stmt, 0))
        let pdfName = String(cString: pdfNameC)
        let page = Int(sqlite3_column_int(stmt, 2))
        let chunkIndex = Int(sqlite3_column_int(stmt, 3))
        let text = String(cString: textC)

        let blob = sqlite3_column_blob(stmt, 5)
        let size = sqlite3_column_bytes(stmt, 5)
        let count = Int(size) / MemoryLayout<Float>.size

        guard let blob else { return nil }
        let buffer = blob.bindMemory(to: Float.self, capacity: count)
        let embedding = Array(UnsafeBufferPointer(start: buffer, count: count))

        return VectorRecord(
            id: id,
            pdfName: pdfName,
            page: page,
            chunkIndex: chunkIndex,
            text: text,
            embedding: embedding
        )
    }
}

