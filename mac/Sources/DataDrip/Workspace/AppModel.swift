import Foundation
import Observation
import DataDripCore

enum WorkspaceStartup {
    case notStarted
    case loading
    case ready
    case failed(String)
}

/// Workspace commands keep selection, recovery, and connection changes consistent for every UI entry point.
@MainActor @Observable
final class AppModel {
    private(set) var connections: [ConnectionProfile] = []
    private(set) var documents: [QueryDocument] = []
    private(set) var selectedDocumentID: UUID?
    private(set) var selectedConnectionID: UUID?
    private(set) var catalogs: [UUID: CatalogState] = [:]
    private(set) var history: [HistoryEntry] = []
    private(set) var startup: WorkspaceStartup = .notStarted
    var showExplorer = true
    private(set) var showOutput = true
    private(set) var outputMaximized = false
    var notice: String?
    var rowLimit = QueryResult.defaultRowLimit
    private var freshWorkspace = true
    private var closedDocuments: [ConsoleDraft] = []
    private var saveTask: Task<Void, Never>?
    private let store: WorkspaceStore
    private let factory: SessionFactory

    var document: QueryDocument? { documents.first { $0.id == selectedDocumentID } }
    var selectedConnection: ConnectionProfile? { profile(document?.connectionID ?? selectedConnectionID) }
    var hasActiveOperations: Bool { documents.contains { $0.running || $0.hasTransaction } }

    init(directory: URL? = nil, factory: SessionFactory = SessionFactory()) {
        store = WorkspaceStore(directory: directory)
        self.factory = factory
        do {
            if let saved = try store.load() {
                freshWorkspace = false
                connections = saved.connections
                documents = saved.documents.filter { draft in saved.connections.contains { $0.id == draft.connectionID } }
                    .map { restore($0) }
                selectedDocumentID = saved.selectedDocument
                history = Array(saved.history.prefix(WorkspacePolicy.historyLimit))
                closedDocuments = Array((saved.closedDocuments ?? []).suffix(WorkspacePolicy.closedConsoleLimit))
            }
        } catch { notice = error.localizedDescription }
        if connections.isEmpty {
            connections = [DemoDatabase.profile(at: store.directory.appendingPathComponent("demo.sqlite"))]
        }
        selectedConnectionID = connections.first?.id
        if documents.isEmpty, let connection = connections.first { _ = insertConsole(for: connection) }
        if document == nil { selectedDocumentID = documents.first?.id }
        if let document { selectedConnectionID = document.connectionID }
    }

    /// Only the initial app-owned sample may run automatically; restoration never replays saved SQL.
    func start() async {
        switch startup {
        case .loading, .ready: return
        case .notStarted, .failed: break
        }
        startup = .loading
        let initialDocument = freshWorkspace ? document : nil
        do {
            if let demo = connections.first(where: \.isDemo) {
                try await DemoDatabase.prepare(at: URL(fileURLWithPath: demo.database))
                await refresh(demo.id)
                if let initialDocument, initialDocument.connectionID == demo.id,
                   initialDocument.sql == DemoDatabase.starterSQL(limit: rowLimit) {
                    await run(initialDocument)
                }
            }
            startup = .ready
            persist()
        } catch {
            startup = .failed(error.localizedDescription)
            notice = error.localizedDescription
        }
    }

    func profile(_ id: UUID?) -> ConnectionProfile? { connections.first { $0.id == id } }

    func selectConnection(_ id: UUID) {
        guard profile(id) != nil else { return }
        selectedConnectionID = id
    }

    func selectDocument(_ id: UUID) {
        guard let document = documents.first(where: { $0.id == id }) else { return }
        selectedDocumentID = id
        selectedConnectionID = document.connectionID
        scheduleSave()
    }

    /// A restart must recover the intended SQL, never an intermediate blank console from an import or history action.
    @discardableResult func newConsole(connectionID: UUID? = nil, sql: String? = nil, title: String? = nil) -> QueryDocument? {
        guard let connection = profile(connectionID ?? selectedConnectionID ?? connections.first?.id) else { return nil }
        let document = insertConsole(for: connection, sql: sql, title: title)
        selectDocument(document.id)
        persist()
        return document
    }

    private func insertConsole(for connection: ConnectionProfile, sql: String? = nil, title: String? = nil) -> QueryDocument {
        let number = documents.filter { $0.connectionID == connection.id && $0.table == nil }.count + 1
        let starter = connection.isDemo ? DemoDatabase.starterSQL(limit: rowLimit) : "-- \(connection.name)\nSELECT 1 AS connected;"
        let document = QueryDocument(connectionID: connection.id, title: title ?? "console_\(number)", sql: sql ?? starter,
                                     draftChanged: { [weak self] in self?.scheduleSave() })
        documents.append(document)
        return document
    }

    private func restore(_ draft: ConsoleDraft) -> QueryDocument {
        QueryDocument(draft: draft, draftChanged: { [weak self] in self?.scheduleSave() })
    }

    func closeDocument(_ document: QueryDocument) {
        guard documents.contains(where: { $0.id == document.id }), !document.running else { return }
        guard !document.hasTransaction else {
            notice = "This console has an open transaction. Run COMMIT or ROLLBACK before closing it."
            return
        }
        document.closeSession()
        if let draft = document.draft {
            closedDocuments.append(draft)
            closedDocuments = Array(closedDocuments.suffix(WorkspacePolicy.closedConsoleLimit))
        }
        documents.removeAll { $0.id == document.id }
        if selectedDocumentID == document.id {
            selectedDocumentID = nil
            if let next = documents.last { selectDocument(next.id) }
        }
        persist()
    }

    func reopenClosedConsole() {
        while let saved = closedDocuments.popLast() {
            guard profile(saved.connectionID) != nil else { continue }
            let document = restore(saved)
            documents.append(document)
            selectDocument(document.id)
            persist()
            return
        }
    }

    func openHistory(_ entry: HistoryEntry) {
        _ = newConsole(connectionID: entry.connectionID, sql: entry.sql)
    }

    func openTable(_ object: DatabaseObject, connectionID: UUID) {
        guard profile(connectionID) != nil else { return }
        if let existing = documents.first(where: { $0.table?.id == object.id && $0.connectionID == connectionID }) {
            selectDocument(existing.id)
            return
        }
        do {
            let sql = try TableQuery(object: object).sql(limit: rowLimit)
            let document = QueryDocument(connectionID: connectionID, title: object.displayName, sql: sql, table: object,
                                         draftChanged: { [weak self] in self?.scheduleSave() })
            documents.append(document)
            selectDocument(document.id)
            Task { await run(document, request: .script) }
        } catch { notice = error.localizedDescription }
    }

    func applyTableFilter(_ document: QueryDocument) {
        guard documents.contains(where: { $0 === document }), !document.running else { return }
        do {
            try document.updateTableQuery(limit: rowLimit)
            Task { await run(document, request: .script) }
        } catch { notice = error.localizedDescription }
    }

    /// Results stay with the initiating console when a user switches tabs during execution.
    func run(_ target: QueryDocument? = nil, request: QueryRunRequest = .currentStatement) async {
        guard let document = target ?? document, documents.contains(where: { $0 === document }),
              let profile = profile(document.connectionID), !document.running,
              !document.sql(for: request).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        showOutput = true
        guard let entry = await document.execute(request, profile: profile, factory: factory, limit: rowLimit) else { return }
        history.insert(entry, at: 0)
        history = Array(history.prefix(WorkspacePolicy.historyLimit))
        persist()
        if entry.succeeded && catalogs[profile.id] == nil && !profile.isDemo { await refresh(profile.id) }
    }

    func stop() {
        document?.stop()
    }

    func refresh(_ id: UUID) async {
        guard let profile = profile(id), catalogs[id]?.isLoading != true else { return }
        let request = UUID()
        let previous = catalogs[id]?.objects
        catalogs[id] = .loading(request: request, previous: previous)
        do {
            let objects = try await factory.objects(for: profile)
            guard catalogs[id]?.requestID == request, self.profile(id) == profile else { return }
            catalogs[id] = .loaded(objects)
        } catch {
            guard catalogs[id]?.requestID == request else { return }
            catalogs[id] = .failed(error.localizedDescription, previous: previous)
            notice = error.localizedDescription
        }
    }

    func savedPassword(for id: UUID) throws -> String { try factory.savedPassword(for: id) }
    func testConnection(_ profile: ConnectionProfile, password: String) async throws { try await factory.test(profile, password: password) }

    /// Configuration changes atomically invalidate idle sessions, cached catalogs, and previous-server results.
    func saveConnection(_ profile: ConnectionProfile, password: String, remember: Bool) throws {
        try profile.validate()
        let affected = documents.filter { $0.connectionID == profile.id }
        guard !affected.contains(where: { $0.running || $0.hasTransaction }) else {
            throw DatabaseError("Finish running queries and transactions before changing this connection.")
        }
        try factory.saveCredentials(for: profile, password: password, remember: remember)
        for document in affected { document.invalidateConnection() }
        if let index = connections.firstIndex(where: { $0.id == profile.id }) { connections[index] = profile }
        else { connections.append(profile) }
        catalogs[profile.id] = nil
        selectConnection(profile.id)
        persist()
    }

    func toggleOutput() { showOutput.toggle(); outputMaximized = false }
    func maximizeOutput() { showOutput = true; outputMaximized.toggle() }
    func hideOutput() { showOutput = false; outputMaximized = false }

    /// Debouncing belongs to draft persistence, regardless of whether edits come from the editor or another command.
    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(500)) }
            catch is CancellationError { return }
            catch { self?.notice = error.localizedDescription; return }
            guard let self, !Task.isCancelled else { return }
            self.saveTask = nil
            self.persist()
        }
    }

    func persist() {
        saveTask?.cancel()
        saveTask = nil
        let snapshot = WorkspaceSnapshot(connections: connections, documents: documents.compactMap(\.draft),
            selectedDocument: selectedDocumentID, history: history, closedDocuments: closedDocuments)
        do { try store.save(snapshot) }
        catch { notice = "Could not save workspace: \(error.localizedDescription)" }
    }
}
