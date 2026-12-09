import Foundation
import CDatabase

/// Only the owning DatabaseSession actor accesses this connection; native resource cleanup stays with the SQLite driver.
final class SQLiteConnection {
    private var handle: OpaquePointer?
    private static let busyTimeoutMilliseconds: Int32 = 5000
    private static let catalogRowLimit = 10000

    init(profile: ConnectionProfile) throws {
        var database: OpaquePointer?
        let code = sqlite3_open_v2(profile.database, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard code == SQLITE_OK, let database else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "Cannot open SQLite database."
            if let database { sqlite3_close(database) }
            throw DatabaseError(message)
        }
        handle = database
        sqlite3_busy_timeout(database, Self.busyTimeoutMilliseconds)
    }

    deinit { if let handle { sqlite3_close(handle) } }

    var isConnected: Bool { handle != nil }
    var transactionState: TransactionState {
        guard let handle else { return .disconnected }
        return sqlite3_get_autocommit(handle) == 1 ? .idle : .active
    }

    func close() {
        if let handle { sqlite3_close(handle) }
        handle = nil
    }

    /// Interrupt requests made before sqlite3_step need a progress callback: sqlite3_interrupt alone ignores an idle VM.
    func execute(_ sql: String, limit: Int, cancellation: QueryCancellation) throws -> [QueryResult] {
        try cancellation.checkRequest()
        guard let database = handle else { throw DatabaseError("Not connected.") }
        sqlite3_progress_handler(database, 1000, { context in
            guard let context else { return 0 }
            return Unmanaged<QueryCancellation>.fromOpaque(context).takeUnretainedValue().isRequested ? 1 : 0
        }, Unmanaged.passUnretained(cancellation).toOpaque())
        defer { sqlite3_progress_handler(database, 0, nil, nil) }
        try cancellation.install(.sqlite(database))

        return try sql.withCString { base in
            var cursor: UnsafePointer<CChar>? = base
            var results: [QueryResult] = []
            while let pointer = cursor, pointer.pointee != 0 {
                try cancellation.checkRequest()
                var statement: OpaquePointer?
                var tail: UnsafePointer<CChar>?
                guard sqlite3_prepare_v2(database, pointer, -1, &statement, &tail) == SQLITE_OK else {
                    throw DatabaseError(String(cString: sqlite3_errmsg(database)))
                }
                cursor = tail
                guard let statement else { continue }
                defer { sqlite3_finalize(statement) }
                let count = Int(sqlite3_column_count(statement))
                let columns = (0..<count).map { String(cString: sqlite3_column_name(statement, Int32($0))) }
                var rows: [[String?]] = []
                var total = 0
                var step = sqlite3_step(statement)
                while step == SQLITE_ROW {
                    total += 1
                    if rows.count < limit {
                        rows.append((0..<count).map { Self.value(in: statement, column: Int32($0)) })
                    }
                    try cancellation.checkRequest()
                    step = sqlite3_step(statement)
                }
                guard step == SQLITE_DONE else {
                    throw DatabaseError(step == SQLITE_INTERRUPT ? "Cancelled" : String(cString: sqlite3_errmsg(database)))
                }
                let command = count == 0 ? "Statement completed. \(sqlite3_changes(database)) rows affected." : "\(total) rows returned."
                results.append(QueryResult(columns: columns, rows: rows, totalRows: total, command: command))
            }
            return results
        }
    }

    /// The tree needs complete object and column lists, independent of the user's result-preview limit.
    func objects() throws -> [DatabaseObject] {
        let tables = try catalogRows("SELECT name, type FROM sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite_%' ORDER BY name;")
        return try tables.map { row in
            let name = row[0] ?? ""
            let columns = try catalogRows("PRAGMA table_info(\(SQLText.quoteIdentifier(name)));")
            return DatabaseObject(schema: "main", name: name, kind: row[1] == "view" ? .view : .table,
                                  columns: columns.map { DatabaseColumn(name: $0[1] ?? "", type: $0[2] ?? "") })
        }
    }

    /// Catalog queries must never take ownership of a console's cancellation token.
    private func catalogRows(_ sql: String) throws -> [[String?]] {
        let cancellation = QueryCancellation()
        return try cancellation.withExecution {
            try completeCatalogRows(execute(sql, limit: Self.catalogRowLimit, cancellation: cancellation))
        }
    }

    private static func value(in statement: OpaquePointer, column: Int32) -> String? {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_NULL: return nil
        case SQLITE_BLOB: return "[BLOB: \(sqlite3_column_bytes(statement, column)) bytes]"
        default:
            guard let text = sqlite3_column_text(statement, column) else { return "" }
            let length = Int(sqlite3_column_bytes(statement, column))
            return String(decoding: UnsafeBufferPointer(start: text, count: length), as: UTF8.self)
        }
    }
}
