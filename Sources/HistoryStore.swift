import Foundation
import SQLite3

enum DeskError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}

enum ClipKind: String { case text, image, files }

struct Clip {
    var kind: ClipKind
    var label: String
    var format = ""
    var bytes = Data()
}

struct HistoryRow {
    let id: Int64
    let kind: ClipKind
    let title: String
    let date: Date
}

private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// The owner confines this connection and all statements to one serial queue.
final class HistoryStore {
    private var db: OpaquePointer?

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let url = directory.appendingPathComponent("History.sqlite3")
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            sqlite3_close(db)
            db = nil
            throw DeskError.message("无法打开本地历史数据库。")
        }
        sqlite3_busy_timeout(db, 2000)
        try execute("PRAGMA secure_delete=ON")
        try execute("""
            CREATE TABLE IF NOT EXISTS clips (
              id INTEGER PRIMARY KEY AUTOINCREMENT, at REAL NOT NULL, kind TEXT NOT NULL,
              label TEXT NOT NULL, format TEXT NOT NULL, payload BLOB
            )
            """)
        try execute("CREATE INDEX IF NOT EXISTS clips_time ON clips(at)")
    }

    deinit { sqlite3_close(db) }

    private func failure() -> DeskError {
        .message("本地历史数据库操作失败（\(sqlite3_errcode(db))）。")
    }

    private func statement<T>(_ sql: String, _ body: (OpaquePointer) throws -> T) throws -> T {
        var pointer: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &pointer, nil) == SQLITE_OK, let s = pointer else {
            throw failure()
        }
        defer { sqlite3_finalize(s) }
        return try body(s)
    }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }

    private func finish(_ s: OpaquePointer) throws {
        guard sqlite3_step(s) == SQLITE_DONE else { throw failure() }
    }

    private func bind(_ text: String, to s: OpaquePointer, _ index: Int32) throws {
        let result = text.withCString { sqlite3_bind_text(s, index, $0, Int32(text.utf8.count), transient) }
        guard result == SQLITE_OK else { throw failure() }
    }

    private func string(_ s: OpaquePointer, _ column: Int32) -> String {
        guard let ptr = sqlite3_column_text(s, column) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: ptr, count: Int(sqlite3_column_bytes(s, column))), as: UTF8.self)
    }

    func insert(_ clip: Clip, at date: Date = Date()) throws {
        try statement("INSERT INTO clips(at,kind,label,format,payload) VALUES (?,?,?,?,?)") { s in
            sqlite3_bind_double(s, 1, date.timeIntervalSince1970)
            try bind(clip.kind.rawValue, to: s, 2)
            try bind(clip.label, to: s, 3)
            try bind(clip.format, to: s, 4)
            if !clip.bytes.isEmpty {
                let rc = clip.bytes.withUnsafeBytes {
                    sqlite3_bind_blob(s, 5, $0.baseAddress, Int32($0.count), transient)
                }
                guard rc == SQLITE_OK else { throw failure() }
            }
            try finish(s)
        }
    }

    func rows(search: String, before: Int64 = Int64.max, limit: Int = 100) throws -> [HistoryRow] {
        // Only read preview text here. Image payloads stay on disk until requested.
        try statement("""
            SELECT id,kind,substr(label,1,220),at FROM clips
            WHERE id < ? AND (? = '' OR instr(lower(label),lower(?)) > 0)
            ORDER BY id DESC LIMIT ?
            """) { s in
            sqlite3_bind_int64(s, 1, before)
            try bind(search, to: s, 2)
            try bind(search, to: s, 3)
            sqlite3_bind_int64(s, 4, Int64(limit))
            var result: [HistoryRow] = []
            var rc = sqlite3_step(s)
            while rc == SQLITE_ROW {
                if let kind = ClipKind(rawValue: string(s, 1)) {
                    result.append(HistoryRow(id: sqlite3_column_int64(s, 0), kind: kind,
                        title: string(s, 2), date: Date(timeIntervalSince1970: sqlite3_column_double(s, 3))))
                }
                rc = sqlite3_step(s)
            }
            guard rc == SQLITE_DONE else { throw failure() }
            return result
        }
    }

    func get(_ id: Int64) throws -> Clip? {
        try statement("SELECT kind,label,format,payload FROM clips WHERE id=?") { s in
            sqlite3_bind_int64(s, 1, id)
            let rc = sqlite3_step(s)
            if rc == SQLITE_DONE { return nil }
            guard rc == SQLITE_ROW, let kind = ClipKind(rawValue: string(s, 0)) else { throw failure() }
            let data = sqlite3_column_blob(s, 3).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(s, 3))) } ?? Data()
            return Clip(kind: kind, label: string(s, 1), format: string(s, 2), bytes: data)
        }
    }

    func remove(_ id: Int64) throws {
        try statement("DELETE FROM clips WHERE id=?") { s in
            sqlite3_bind_int64(s, 1, id)
            try finish(s)
        }
    }

    func clear() throws { try execute("DELETE FROM clips") }

    func prune(days: Int, now: Date = Date()) throws {
        try statement("DELETE FROM clips WHERE at <= ?") { s in
            sqlite3_bind_double(s, 1, now.timeIntervalSince1970 - Double(days) * 86400)
            try finish(s)
        }
    }
}
