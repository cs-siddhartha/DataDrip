import Foundation

public enum DatabaseKind: String, Codable, CaseIterable, Sendable {
    case sqlite = "SQLite", postgres = "PostgreSQL"
}

/// Saved connection configuration deliberately excludes credentials.
public struct ConnectionProfile: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: DatabaseKind
    public var host: String
    public var port: String
    public var database: String
    public var username: String
    public var sslMode: String
    public var isDemo: Bool

    public init(id: UUID = UUID(), name: String = "Local PostgreSQL", kind: DatabaseKind = .postgres,
                host: String = "localhost", port: String = "5432", database: String = "postgres",
                username: String = NSUserName(), sslMode: String = "prefer", isDemo: Bool = false) {
        self.id = id; self.name = name; self.kind = kind; self.host = host; self.port = port
        self.database = database; self.username = username; self.sslMode = sslMode; self.isDemo = isDemo
    }

}

public enum TransactionState: Equatable, Sendable {
    case idle, active, failed, disconnected

    public var hasTransaction: Bool { self == .active || self == .failed }
}

public struct QueryResult: Identifiable, Sendable {
    public static let defaultRowLimit = 500
    public let id = UUID()
    public let columns: [String]
    public let rows: [[String?]]
    public let totalRows: Int
    public let command: String
    public var isTruncated: Bool { totalRows > rows.count }
    public init(columns: [String], rows: [[String?]], totalRows: Int, command: String = "") {
        self.columns = columns; self.rows = rows; self.totalRows = totalRows; self.command = command
    }

    /// RFC 4180 escaping supports commas, quotes, and embedded newlines in exported cells.
    public func csv() -> String {
        func escape(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let header = columns.map(escape).joined(separator: ",")
        return ([header] + rows.map { $0.map { $0.map(escape) ?? "" }.joined(separator: ",") }).joined(separator: "\r\n") + "\r\n"
    }

    /// Copy scopes may differ between a grid selection and the full result; clipboard text keeps SQL NULL explicit.
    public func tsv(rowIndices: [Int]? = nil, columnIndices: [Int]? = nil) -> String {
        let selectedColumns = (columnIndices ?? Array(columns.indices)).filter { columns.indices.contains($0) }
        let selectedRows = (rowIndices ?? Array(rows.indices)).filter { rows.indices.contains($0) }
        let header = selectedColumns.map { columns[$0] }.joined(separator: "\t")
        let values = selectedRows.map { row in
            selectedColumns.map { rows[row][$0] ?? "NULL" }.joined(separator: "\t")
        }
        return ([header] + values).joined(separator: "\n")
    }
}

public struct QueryExecution: Sendable {
    public let results: [QueryResult]
    public let elapsed: TimeInterval
    public let transaction: TransactionState
}

public struct DatabaseError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
