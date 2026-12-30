// Reads the Messages database on this Mac. Read-only: it can't change, send or upload anything.
// This file and Recap.swift are the only code that touches your texts.
import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQL
#endif

struct Problem: Error { let message: String }

final class MessagesDB {
    private let db: OpaquePointer
    private(set) var columns = Set<String>()

    init(folder: URL) throws {
        var p: OpaquePointer?
        let file = folder.appendingPathComponent("chat.db").path
        guard sqlite3_open_v2(file, &p, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK, let h = p else {
            sqlite3_close(p); throw Problem(message: "We couldn’t open that folder. Pick the one called Messages and click Open.")
        }
        db = h
        sqlite3_busy_timeout(db, 5000)
        try each("PRAGMA query_only=ON") { _ in }
        try each("PRAGMA table_info(message)") { columns.insert($0.string(1)) }
        guard columns.contains("date") else { throw Problem(message: "That folder doesn’t have your texts in it. Pick the one called Messages.") }
    }
    deinit { sqlite3_close_v2(db) }

    struct Row {
        let s: OpaquePointer
        func int(_ i: Int32) -> Int64 { sqlite3_column_int64(s, i) }
        func string(_ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
        func bytes(_ i: Int32) -> UnsafeRawBufferPointer? {
            guard let p = sqlite3_column_blob(s, i) else { return nil }
            return UnsafeRawBufferPointer(start: p, count: Int(sqlite3_column_bytes(s, i)))
        }
    }
    func each(_ sql: String, _ body: (Row) -> Void) throws {
        var q: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &q, nil) == SQLITE_OK, let s = q else {
            throw Problem(message: "Your Mac wouldn’t let us read your texts (code \(sqlite3_errcode(db))). Pick the Messages folder itself, not a file inside it.")
        }
        defer { sqlite3_finalize(s) }
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: body(Row(s: s))
            case SQLITE_DONE: return
            default: throw Problem(message: "Messages is busy right now. Quit the Messages app and try again.")
            }
        }
    }
    /// Real texts only: no reactions, no "X named the conversation", nothing unsent or failed.
    var filter: String {
        var f = ["item_type", "is_system_message", "is_service_message", "is_auto_reply", "error", "date_retracted"]
            .filter(columns.contains).map { " AND coalesce(m.\($0),0)=0" }.joined()
        if columns.contains("associated_message_type") { f += " AND coalesce(m.associated_message_type,0) NOT BETWEEN 1000 AND 3999" }
        return f
    }
}

/// Newer texts are stored as an archived attributed string. This pulls the plain text out.
func bodyText(_ b: UnsafeRawBufferPointer) -> String {
    let n = b.count
    var i = 0
    while i + 1 < n, !(b[i] == 1 && b[i + 1] == 43) { i += 1 }
    i += 2
    guard i < n else { return "" }
    var len = Int(b[i]); i += 1
    if len == 129 || len == 130 {
        let w = len == 129 ? 2 : 4
        guard i + w <= n else { return "" }
        len = 0
        for j in 0..<w { len += Int(b[i + j]) << (8 * j) }
        i += w
    } else if len > 127 { return "" }
    guard len > 0, i + len <= n else { return "" }
    return String(decoding: UnsafeRawBufferPointer(rebasing: b[i..<i + len]), as: UTF8.self)
}

/// One form for every way a number or email can be written.
func addressKey(_ raw: String) -> String {
    let a = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if a.contains("@") { return a }
    let d = a.filter { $0.isASCII && $0.isNumber }
    if d.count < 7 || a.contains(where: { $0.isLetter }) { return "" }   // short codes and businesses
    return "+" + (d.count == 10 && !a.hasPrefix("+") ? "1" : "") + d
}
