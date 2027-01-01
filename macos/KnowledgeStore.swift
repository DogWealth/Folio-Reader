import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct FolioError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Thread-safe SQLite store matching Windows KnowledgeStore.cs schema and optimistic concurrency.
final class KnowledgeStore {
    private let queue = DispatchQueue(label: "com.zhiyefolio.reader.sqlite")
    private var db: OpaquePointer?

    init(path: String) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let openStatus = sqlite3_open_v2(path, &handle, flags, nil)
        self.db = handle
        do {
            try check(openStatus)
            try check(sqlite3_busy_timeout(handle, 3000))
            _ = try runUnsafe(
                "CREATE TABLE IF NOT EXISTS notes (id TEXT PRIMARY KEY, revision INTEGER NOT NULL, updated INTEGER NOT NULL, payload TEXT NOT NULL)",
                args: []
            )
        } catch {
            close()
            throw error
        }
    }

    deinit {
        close()
    }

    func close() {
        queue.sync {
            if let handle = db {
                sqlite3_close_v2(handle)
                db = nil
            }
        }
    }

    private enum BindValue {
        case text(String)
        case int64(Int64)
    }

    private func check(_ status: Int32) throws {
        if status != SQLITE_OK {
            let detail: String
            if let handle = db, let cStr = sqlite3_errmsg(handle) {
                detail = String(cString: cStr)
            } else {
                detail = ""
            }
            throw FolioError("知识库读写失败。" + detail)
        }
    }

    private func runUnsafe(_ sql: String, args: [BindValue]) throws -> [String] {
        guard let handle = db else {
            throw FolioError("知识库已关闭。")
        }
        var stmt: OpaquePointer?
        try check(sqlite3_prepare_v2(handle, sql, -1, &stmt, nil))
        defer { sqlite3_finalize(stmt) }

        for (index, arg) in args.enumerated() {
            let pos = Int32(index + 1)
            switch arg {
            case .text(let s):
                try check(sqlite3_bind_text(stmt, pos, s, -1, sqliteTransient))
            case .int64(let n):
                try check(sqlite3_bind_int64(stmt, pos, n))
            }
        }

        var rows: [String] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_ROW {
                if let ptr = sqlite3_column_text(stmt, 0) {
                    rows.append(String(cString: ptr))
                } else {
                    rows.append("")
                }
            } else if step == SQLITE_DONE {
                break
            } else {
                try check(step)
            }
        }
        return rows
    }

    func page(offset: Int) throws -> [String] {
        try queue.sync {
            try runUnsafe(
                "SELECT payload FROM notes ORDER BY updated DESC, id LIMIT 10 OFFSET ?",
                args: [.int64(Int64(max(0, offset)))]
            )
        }
    }

    func save(id: String, revision: Int, updated: Int64, payload: String) throws {
        if payload.utf16.count > 300_000 {
            throw FolioError("笔记太长，请分成几条保存。")
        }
        try queue.sync {
            guard let handle = db else {
                throw FolioError("知识库已关闭。")
            }
            if revision == 1 {
                _ = try runUnsafe(
                    "INSERT OR IGNORE INTO notes(id,revision,updated,payload) VALUES(?,1,?,?)",
                    args: [.text(id), .int64(updated), .text(payload)]
                )
            } else {
                _ = try runUnsafe(
                    "UPDATE notes SET revision=revision+1,updated=?,payload=? WHERE id=? AND revision=?",
                    args: [.int64(updated), .text(payload), .text(id), .int64(Int64(revision - 1))]
                )
            }
            if sqlite3_changes(handle) != 1 {
                throw FolioError("这条笔记在其他窗口有更新。请先复制修改内容，然后重新打开知识库。")
            }
        }
    }
}
