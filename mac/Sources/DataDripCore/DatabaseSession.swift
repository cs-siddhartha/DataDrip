import Foundation

/// Each console owns one session actor so native drivers preserve transactions without blocking UI work.
public actor DatabaseSession {
    private enum Backend {
        case sqlite(SQLiteConnection)
        case postgres(PostgresConnection)
    }

    private let profile: ConnectionProfile
    private let password: String
    private let libraryPaths: [String]
    private var backend: Backend?

    public init(profile: ConnectionProfile, password: String = "", libraryPaths: [String] = []) {
        self.profile = profile
        self.password = password
        self.libraryPaths = libraryPaths
    }

    public func close() {
        switch backend {
        case .sqlite(let connection): connection.close()
        case .postgres(let connection): connection.close()
        case nil: break
        }
        backend = nil
    }

    public func connect() throws {
        switch backend {
        case .sqlite(let connection) where connection.isConnected: return
        case .postgres(let connection) where connection.isConnected: return
        default: break
        }
        switch profile.kind {
        case .sqlite: backend = .sqlite(try SQLiteConnection(profile: profile))
        case .postgres: backend = .postgres(try PostgresConnection(profile: profile, password: password, libraryPaths: libraryPaths))
        }
    }

    /// Claiming before connection setup keeps cancellation ownership independent of driver side effects.
    public func execute(_ sql: String, limit: Int = QueryResult.defaultRowLimit, cancellation: QueryCancellation = QueryCancellation()) throws -> QueryExecution {
        try cancellation.withExecution {
            try connect()
            let start = Date()
            let results: [QueryResult]
            switch backend {
            case .sqlite(let connection):
                results = try connection.execute(sql, limit: max(1, limit), cancellation: cancellation)
            case .postgres(let connection):
                results = try connection.execute(sql, limit: max(1, limit), cancellation: cancellation)
            case nil:
                throw DatabaseError("Not connected.")
            }
            return QueryExecution(results: results, elapsed: Date().timeIntervalSince(start), transaction: transactionState())
        }
    }

    public func transactionState() -> TransactionState {
        switch backend {
        case .sqlite(let connection): connection.transactionState
        case .postgres(let connection): connection.transactionState
        case nil: .disconnected
        }
    }

    public func objects() throws -> [DatabaseObject] {
        try connect()
        switch backend {
        case .sqlite(let connection): return try connection.objects()
        case .postgres(let connection): return try connection.objects()
        case nil: throw DatabaseError("Not connected.")
        }
    }
}
