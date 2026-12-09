import Foundation
import Observation
import DataDripCore

enum QueryRunRequest {
    case currentStatement
    case script
    case rerun
}

enum OutputSelection {
    case messages(lastResult: UUID?)
    case result(UUID)
}

/// A console's native session stays with its SQL and results, independent of workspace selection.
@MainActor @Observable
final class QueryDocument: Identifiable {
    let id: UUID
    let connectionID: UUID
    var title: String
    var sql: String { didSet { if sql != oldValue { draftChanged() } } }
    let table: DatabaseObject?
    var selection = NSRange(location: 0, length: 0)
    var whereClause = ""
    var orderClause = ""
    private(set) var results: [QueryResult] = []
    private(set) var outputSelection: OutputSelection = .messages(lastResult: nil)
    private(set) var output = "Run a query to view results."
    private(set) var error: String?
    private(set) var elapsed: TimeInterval?
    private(set) var transaction: TransactionState = .idle
    private(set) var executedSQL = ""
    private var session: DatabaseSession?
    private var cancellation: QueryCancellation?
    private let draftChanged: () -> Void

    init(id: UUID = UUID(), connectionID: UUID, title: String, sql: String,
         table: DatabaseObject? = nil, draftChanged: @escaping () -> Void) {
        self.id = id; self.connectionID = connectionID; self.title = title; self.sql = sql
        self.table = table; self.draftChanged = draftChanged
    }

    convenience init(draft: ConsoleDraft, draftChanged: @escaping () -> Void) {
        self.init(id: draft.id, connectionID: draft.connectionID, title: draft.title, sql: draft.sql, draftChanged: draftChanged)
    }

    var draft: ConsoleDraft? {
        guard table == nil else { return nil }
        return ConsoleDraft(id: id, connectionID: connectionID, title: title, sql: sql)
    }
    var running: Bool { cancellation != nil }
    var hasTransaction: Bool { transaction.hasTransaction }
    var isShowingMessages: Bool { if case .messages = outputSelection { true } else { false } }
    var currentResult: QueryResult? {
        let id: UUID?
        switch outputSelection {
        case .messages(let lastResult): id = lastResult
        case .result(let selected): id = selected
        }
        return results.first { $0.id == id } ?? results.first { !$0.columns.isEmpty } ?? results.first
    }

    func showMessages() { outputSelection = .messages(lastResult: currentResult?.id) }
    func selectResult(id: UUID) {
        guard results.contains(where: { $0.id == id && !$0.columns.isEmpty }) else { return }
        outputSelection = .result(id)
    }

    func sql(for request: QueryRunRequest) -> String {
        switch request {
        case .currentStatement: table == nil ? SQLText.currentStatement(in: sql, selection: selection) : sql
        case .script: sql
        case .rerun: executedSQL
        }
    }

    /// Table preview construction is shared by opening, filtering, and changing the preview limit.
    func updateTableQuery(limit: Int) throws {
        guard let table else { return }
        sql = try TableQuery(object: table, whereClause: whereClause, orderClause: orderClause).sql(limit: limit)
    }

    /// Resolve the request before awaiting so subsequent edits and tab changes cannot redirect the operation.
    func execute(_ request: QueryRunRequest, profile: ConnectionProfile, factory: SessionFactory, limit: Int) async -> HistoryEntry? {
        guard !running else { return nil }
        let statement = sql(for: request)
        guard !statement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let token = QueryCancellation()
        cancellation = token
        error = nil
        output = "Running… Previous results, if present, belong to the earlier execution."
        let started = Date()
        defer { cancellation = nil }
        do {
            if session == nil { session = try factory.makeSession(for: profile) }
            guard let session else { throw DatabaseError("Select a connection.") }
            let execution = try await session.execute(statement, limit: limit, cancellation: token)
            results = execution.results
            if let result = results.first(where: { !$0.columns.isEmpty }) { selectResult(id: result.id) }
            else { showMessages() }
            elapsed = execution.elapsed
            transaction = execution.transaction
            executedSQL = statement
            output = results.map(\.command).joined(separator: "\n") + "\nCompleted in \(Int(execution.elapsed * 1000)) ms."
            return HistoryEntry(connectionID: connectionID, sql: statement, date: started, elapsed: execution.elapsed, succeeded: true)
        } catch {
            self.error = error.localizedDescription
            output = error.localizedDescription + (results.isEmpty ? "" : "\nPrevious results are retained from the earlier execution.")
            if let session { transaction = await session.transactionState() }
            showMessages()
            return HistoryEntry(connectionID: connectionID, sql: statement, date: started, elapsed: Date().timeIntervalSince(started), succeeded: false)
        }
    }

    /// Capturing before the task starts prevents a delayed Stop from targeting a subsequent execution.
    func stop() {
        guard let token = cancellation else { return }
        Task { await token.cancel() }
    }

    /// Profile changes cannot leave previous-server rows presented under a new connection configuration.
    func invalidateConnection() {
        closeSession()
        results = []; executedSQL = ""; elapsed = nil; error = nil; transaction = .idle
        output = "Connection configuration changed. Run a query to refresh results."
        showMessages()
    }

    func closeSession() {
        guard let session else { return }
        self.session = nil
        Task { await session.close() }
    }
}

struct TableQuery {
    let object: DatabaseObject
    var whereClause = ""
    var orderClause = ""

    func sql(limit: Int) throws -> String {
        var sql = "SELECT * FROM \(object.qualifiedName)"
        if !whereClause.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { sql += " WHERE \(whereClause)" }
        if !orderClause.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { sql += " ORDER BY \(orderClause)" }
        sql += " LIMIT \(limit);"
        guard SQLText.statementRanges(sql).count == 1 else { throw DatabaseError("WHERE and ORDER BY accept expressions, not multiple SQL statements.") }
        return sql
    }
}
