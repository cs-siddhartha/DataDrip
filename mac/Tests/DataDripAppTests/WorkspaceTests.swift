import Foundation
import Testing
import DataDripCore
@testable import DataDrip

@MainActor @Test func restoredDraftsDoNotExecuteOnLaunch() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-restore-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = AppModel(directory: directory)
    let profile = try #require(first.connections.first)
    let session = DatabaseSession(profile: profile)
    _ = try await session.execute("CREATE TABLE restore_sentinel(value TEXT); INSERT INTO restore_sentinel VALUES('retained');")
    first.document?.sql = "DELETE FROM restore_sentinel;"
    first.persist()

    let restored = AppModel(directory: directory)
    await restored.start()
    #expect(restored.document?.sql == first.document?.sql)
    #expect(restored.document?.results.isEmpty == true)
    let after = try await session.execute("SELECT value FROM restore_sentinel;")
    #expect(after.results.first?.rows.first?.first == "retained")
    await session.close()
}

@MainActor @Test func consolesKeepSeparateSessionsAndResults() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-sessions-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = AppModel(directory: directory)
    await model.start()
    let first = try #require(model.document)
    first.sql = "CREATE TEMP TABLE console_local(n); INSERT INTO console_local VALUES(4); SELECT n FROM console_local;"
    await model.run(request: .script)
    let second = try #require(model.newConsole(sql: "SELECT * FROM console_local;"))
    await model.run()
    #expect(second.error != nil)
    #expect(first.currentResult?.rows.first?.first == "4")
    model.selectDocument(first.id)
    first.sql = "SELECT n FROM console_local;"
    await model.run()
    #expect(first.error == nil)
    #expect(first.currentResult?.rows.first?.first == "4")
}

@MainActor @Test func openTransactionsPreventClosingAndConnectionChanges() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-transactions-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = AppModel(directory: directory)
    await model.start()
    let document = try #require(model.document)
    document.sql = "BEGIN;"
    await model.run()
    #expect(model.hasActiveOperations)
    model.closeDocument(document)
    #expect(model.documents.contains { $0.id == document.id })
    let profile = try #require(model.connections.first)
    #expect(throws: DatabaseError.self) { try model.saveConnection(profile, password: "", remember: false) }
    document.sql = "ROLLBACK;"
    await model.run()
    #expect(!model.hasActiveOperations)
    model.closeDocument(document)
    #expect(!model.documents.contains { $0.id == document.id })
}

@MainActor @Test func outputMessagesPreserveTheSelectedResultAcrossTabs() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-output-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = AppModel(directory: directory)
    await model.start()
    let first = try #require(model.document)
    first.sql = "SELECT 1; SELECT 2;"
    await model.run(request: .script)
    let secondResult = try #require(first.results.last)
    first.selectResult(id: secondResult.id)
    first.showMessages()
    #expect(first.currentResult?.rows.first?.first == "2")
    let other = try #require(model.newConsole(sql: "SELECT 3;"))
    await model.run()
    #expect(other.currentResult?.rows.first?.first == "3")
    model.selectDocument(first.id)
    #expect(first.isShowingMessages)
    #expect(first.currentResult?.id == secondResult.id)
    #expect(first.currentResult?.csv() == secondResult.csv())
}

@MainActor @Test func rerunningUsesExecutedSQLInsteadOfEditedSQL() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-rerun-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = AppModel(directory: directory)
    await model.start()
    let document = try #require(model.document)
    document.sql = "SELECT 11;"
    await model.run()
    document.sql = "SELECT 22;"
    await model.run(request: .rerun)
    #expect(document.currentResult?.rows.first?.first == "11")
    #expect(document.sql == "SELECT 22;")
}

@MainActor @Test func closedConsolesRecoverAcrossLaunchWithoutExecuting() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-closed-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = AppModel(directory: directory)
    await model.start()
    let document = try #require(model.newConsole(sql: "SELECT 'recover me';"))
    model.closeDocument(document)
    let restored = AppModel(directory: directory)
    await restored.start()
    restored.reopenClosedConsole()
    #expect(restored.document?.id == document.id)
    #expect(restored.document?.sql == document.sql)
    #expect(restored.document?.results.isEmpty == true)
}

@MainActor @Test func removedDocumentsCannotStartQueuedExecution() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-removed-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = AppModel(directory: directory)
    await model.start()
    let document = try #require(model.newConsole(sql: "SELECT 'invisible execution';"))
    model.closeDocument(document)
    let historyCount = model.history.count
    await model.run(document)
    #expect(document.results.isEmpty)
    #expect(model.history.count == historyCount)
}

@MainActor @Test func changingConnectionInvalidatesPreviousServerResults() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-profile-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = AppModel(directory: directory)
    await model.start()
    let document = try #require(model.document)
    #expect(!document.results.isEmpty)
    var profile = try #require(model.connections.first)
    profile.name = "Updated source"
    try model.saveConnection(profile, password: "", remember: false)
    #expect(document.currentResult == nil)
    #expect(document.executedSQL.isEmpty)
    #expect(model.catalogs[profile.id] == nil)
}

@MainActor @Test func unreadableWorkspaceIsPreservedBeforeReplacement() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-corrupt-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let original = Data("{unfinished workspace".utf8)
    try original.write(to: directory.appendingPathComponent("workspace.json"))
    let model = AppModel(directory: directory)
    await model.start()
    let backups = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .filter { $0.lastPathComponent.hasPrefix("workspace-unreadable-") }
    let backup = try #require(backups.first)
    #expect(try Data(contentsOf: backup) == original)
    let restored = AppModel(directory: directory)
    #expect(restored.notice == nil)
    #expect(!restored.documents.isEmpty)
}

@MainActor @Test func legacyWorkspaceWithoutClosedDraftsStillRestores() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-legacy-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let connection = ConnectionProfile(name: "Saved SQLite", kind: .sqlite, database: directory.appendingPathComponent("saved.sqlite").path)
    let documentID = UUID()
    let profileJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(connection))
    let legacy: [String: Any] = ["connections": [profileJSON],
        "documents": [["id": documentID.uuidString, "connectionID": connection.id.uuidString, "title": "saved.sql", "sql": "SELECT 'legacy draft';"]],
        "selectedDocument": documentID.uuidString, "history": []]
    let file = directory.appendingPathComponent("workspace.json")
    try JSONSerialization.data(withJSONObject: legacy).write(to: file)
    let model = AppModel(directory: directory)
    await model.start()
    #expect(model.notice == nil)
    #expect(model.document?.id == documentID)
    #expect(model.document?.sql == "SELECT 'legacy draft';")
    #expect(model.document?.results.isEmpty == true)
    #expect(!FileManager.default.fileExists(atPath: connection.database))
}
