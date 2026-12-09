import Foundation
import Testing
import DataDripCore

@Test func rejectedTokenReusePreservesTheRunningQueryCancellation() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-cancellation-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let rejectedFile = directory.appendingPathComponent("must-not-open.sqlite")
    let running = DatabaseSession(profile: ConnectionProfile(kind: .sqlite, database: ":memory:"))
    let rejected = DatabaseSession(profile: ConnectionProfile(kind: .sqlite, database: rejectedFile.path))
    let cancellation = QueryCancellation()
    let query = Task {
        try await running.execute("WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<1000000000) SELECT SUM(x) FROM n;", cancellation: cancellation)
    }
    try #require(await cancellation.waitUntilInstalled())

    await #expect(throws: DatabaseError.self) {
        try await rejected.execute("CREATE TABLE unexpected(n);", cancellation: cancellation)
    }
    #expect(!FileManager.default.fileExists(atPath: rejectedFile.path))
    #expect(await cancellation.waitUntilInstalled())
    await cancellation.cancel()
    await #expect(throws: DatabaseError.self) { try await query.value }
    let recovered = try await running.execute("SELECT 42;")
    #expect(recovered.results.first?.rows.first?.first == "42")
    await running.close()
    await rejected.close()
}

@Test func cancellationBeforeExecutionDoesNotOpenTheDatabase() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("datadrip-pre-cancel-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("must-not-open.sqlite")
    let session = DatabaseSession(profile: ConnectionProfile(kind: .sqlite, database: file.path))
    let cancellation = QueryCancellation()
    await cancellation.cancel()

    await #expect(throws: DatabaseError.self) {
        try await session.execute("CREATE TABLE unexpected(n);", cancellation: cancellation)
    }
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(await cancellation.waitUntilInstalled() == false)
    await session.close()
}
