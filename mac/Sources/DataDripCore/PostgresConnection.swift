import Foundation
import CDatabase

/// The libpq ABI, serialization, and protocol state remain private to the PostgreSQL implementation.
final class PostgresConnection {
    private var handle: UnsafeMutableRawPointer?
    private static let connectTimeoutSeconds = 8
    private static let catalogRowLimit = 50000

    init(profile: ConnectionProfile, password: String, libraryPaths: [String]) throws {
        let loaded = libraryPaths.contains { dd_load_postgres($0) == 1 } || dd_load_default_postgres() == 1
        guard loaded else {
            throw DatabaseError("PostgreSQL driver unavailable. Build the app with scripts/build.sh, or install libpq with Homebrew.")
        }
        guard let database = dd_connect(Self.connectionString(profile: profile, password: password)) else {
            throw DatabaseError("Cannot allocate a PostgreSQL connection.")
        }
        guard dd_status(database) == Int32(DD_CONNECTION_OK) else {
            let message = String(cString: dd_error(database))
            dd_finish(database)
            throw DatabaseError(message)
        }
        handle = database
    }

    deinit { if let handle { dd_finish(handle) } }

    var isConnected: Bool { handle.map { dd_status($0) == Int32(DD_CONNECTION_OK) } ?? false }
    var transactionState: TransactionState {
        guard let handle, isConnected else { return .disconnected }
        switch dd_transaction(handle) {
        case Int32(DD_TRANSACTION_INTRANS): return .active
        case Int32(DD_TRANSACTION_INERROR): return .failed
        default: return .idle
        }
    }

    func close() {
        if let handle { dd_finish(handle) }
        handle = nil
    }

    /// libpq option quoting prevents credentials and database names from being parsed as additional connection options.
    static func connectionString(profile: ConnectionProfile, password: String) -> String {
        func quote(_ value: String) -> String {
            "'" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
        }
        return ["host": profile.host, "port": profile.port, "dbname": profile.database, "user": profile.username,
                "password": password, "sslmode": profile.sslMode, "connect_timeout": String(connectTimeoutSeconds),
                "application_name": "DataDrip", "client_encoding": "UTF8"]
            .sorted { $0.key < $1.key }.map { "\($0.key)=\(quote($0.value))" }.joined(separator: " ")
    }

    /// A queued cancellation is serviced after PQsendQuery; sending it before a query exists can lose the request.
    func execute(_ sql: String, limit: Int, cancellation: QueryCancellation) throws -> [QueryResult] {
        try cancellation.checkRequest()
        guard let database = handle else { throw DatabaseError("Not connected.") }
        guard dd_send(database, sql) == 1 else { throw DatabaseError(String(cString: dd_error(database))) }
        _ = dd_single_rows(database)
        guard let cancelHandle = dd_cancel_handle(database) else {
            close()
            throw DatabaseError("Could not create the PostgreSQL cancellation handle. The session was disconnected.")
        }
        do { try cancellation.install(.postgres(cancelHandle)) }
        catch { close(); throw error }
        var results: [QueryResult] = []
        var rows: [[String?]] = []
        var total = 0
        var error: String?
        // libpq requires draining all results after an error before the same session can execute another query.
        while let result = dd_result(database) {
            defer { dd_clear(result) }
            switch dd_result_status(result) {
            case Int32(DD_RESULT_COPY_OUT), Int32(DD_RESULT_COPY_IN), Int32(DD_RESULT_COPY_BOTH):
                close()
                throw DatabaseError("COPY streaming is not supported. The session was disconnected. Use SELECT and Export CSV instead.")
            case Int32(DD_RESULT_SINGLE_TUPLE), Int32(DD_RESULT_TUPLES_OK):
                let count = Int(dd_columns(result))
                let columns = (0..<count).map { String(cString: dd_column(result, Int32($0))) }
                for row in 0..<Int(dd_rows(result)) {
                    total += 1
                    if rows.count < limit {
                        rows.append((0..<count).map { column in
                            dd_is_null(result, Int32(row), Int32(column)) == 1 ? nil : String(cString: dd_value(result, Int32(row), Int32(column)))
                        })
                    }
                }
                if dd_result_status(result) == Int32(DD_RESULT_TUPLES_OK) {
                    results.append(QueryResult(columns: columns, rows: rows, totalRows: total, command: String(cString: dd_command(result))))
                    rows = []
                    total = 0
                }
            case Int32(DD_RESULT_COMMAND_OK):
                results.append(QueryResult(columns: [], rows: [], totalRows: 0, command: String(cString: dd_command(result))))
            case Int32(DD_RESULT_EMPTY_QUERY): break
            default: error = String(cString: dd_result_error(result))
            }
        }
        if let error {
            throw DatabaseError(error.isEmpty ? "Unsupported PostgreSQL command. COPY streaming is not supported in this MVP." : error)
        }
        return results
    }

    /// The information schema defines the user-visible catalog; presentation never parses formatted column labels.
    func objects() throws -> [DatabaseObject] {
        let query = """
        SELECT c.table_schema, c.table_name, t.table_type, c.column_name, c.data_type
        FROM information_schema.columns c JOIN information_schema.tables t
          ON t.table_schema=c.table_schema AND t.table_name=c.table_name
        WHERE c.table_schema NOT IN ('pg_catalog','information_schema')
        ORDER BY c.table_schema,c.table_name,c.ordinal_position;
        """
        let cancellation = QueryCancellation()
        let rows = try cancellation.withExecution {
            try completeCatalogRows(execute(query, limit: Self.catalogRowLimit, cancellation: cancellation))
        }
        var objects: [DatabaseObject] = []
        var columns: [DatabaseColumn] = []
        var schema = "", name = ""
        var kind = DatabaseObject.Kind.table
        for row in rows {
            let nextSchema = row[0] ?? "", nextName = row[1] ?? ""
            if nextSchema != schema || nextName != name {
                if !columns.isEmpty { objects.append(DatabaseObject(schema: schema, name: name, kind: kind, columns: columns)) }
                schema = nextSchema; name = nextName; columns = []
                kind = row[2] == "VIEW" ? .view : .table
            }
            columns.append(DatabaseColumn(name: row[3] ?? "", type: row[4] ?? ""))
        }
        if !columns.isEmpty { objects.append(DatabaseObject(schema: schema, name: name, kind: kind, columns: columns)) }
        return objects
    }
}
