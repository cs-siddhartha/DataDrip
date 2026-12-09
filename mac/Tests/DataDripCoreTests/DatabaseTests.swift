import Foundation
import Testing
@testable import DataDripCore

@Test func statementBoundariesRespectQuotedContent() {
    let sql = "SELECT 'a;b'; /* outer /* inner ; */ comment */ SELECT \"x;y\"; -- ;\nSELECT $$body;still body$$;"
    #expect(SQLText.statementRanges(sql).count == 3)
    let procedure = "DO $fn$ BEGIN RAISE NOTICE 'hello;'; END $fn$; SELECT 2;"
    #expect(SQLText.statementRanges(procedure).count == 2)
    #expect(SQLText.statementRanges(#"SELECT E'a\';b'; SELECT 2;"#).count == 2)
    #expect(SQLText.statementRanges("SELECT [semi;colon]; SELECT `a;b`;").count == 2)
}

@Test func selectionUsesUTF16Offsets() {
    let sql = "SELECT '😀';\nSELECT 2;"
    let second = (sql as NSString).range(of: "SELECT 2")
    #expect(SQLText.currentStatement(in: sql, selection: NSRange(location: second.location + 3, length: 0)) == "SELECT 2;")
    #expect(SQLText.currentStatement(in: sql, selection: second) == "SELECT 2")
}

@Test func sqliteExecutesScriptsAndPreservesNull() async throws {
    let db = DatabaseSession(profile: ConnectionProfile(kind: .sqlite, database: ":memory:"))
    let result = try await db.execute("CREATE TABLE t(id INTEGER, name TEXT); INSERT INTO t VALUES(1,NULL),(2,''),(3,'NULL'); SELECT * FROM t ORDER BY id;")
    let rows = try #require(result.results.last?.rows)
    #expect(result.results.count == 3)
    #expect(rows[0][1] == nil)
    #expect(rows[1][1] == "")
    #expect(rows[2][1] == "NULL")
    await db.close()
}

@Test func rowPreviewIsBoundedWithoutDroppingReturningWrites() async throws {
    let db = DatabaseSession(profile: ConnectionProfile(kind: .sqlite, database: ":memory:"))
    _ = try await db.execute("CREATE TABLE t(n); WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<1000) INSERT INTO t SELECT x FROM n;")
    let preview = try await db.execute("SELECT n FROM t;", limit: 10)
    #expect(preview.results[0].rows.count == 10)
    #expect(preview.results[0].totalRows == 1000)
    #expect(preview.results[0].isTruncated)
    _ = try await db.execute("UPDATE t SET n=n+1 RETURNING n;", limit: 10)
    let check = try await db.execute("SELECT MIN(n),MAX(n) FROM t;")
    #expect(check.results[0].rows[0] == ["2", "1001"])
    await db.close()
}

@Test func transactionsAndErrorsKeepSessionUsable() async throws {
    let db = DatabaseSession(profile: ConnectionProfile(kind: .sqlite, database: ":memory:"))
    let begin = try await db.execute("CREATE TABLE t(n); BEGIN; INSERT INTO t VALUES(1);")
    #expect(begin.transaction == .active)
    await #expect(throws: DatabaseError.self) { try await db.execute("SELECT * FROM missing_table;") }
    let rollback = try await db.execute("ROLLBACK; SELECT COUNT(*) FROM t;")
    #expect(rollback.transaction == .idle)
    #expect(rollback.results.last?.rows[0][0] == "0")
    await db.close()
}

@Test func sqliteCancellationInterruptsAndRecovers() async throws {
    let db = DatabaseSession(profile: ConnectionProfile(kind: .sqlite, database: ":memory:"))
    let cancel = QueryCancellation()
    let task = Task { try await db.execute("WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<1000000000) SELECT SUM(x) FROM n;", cancellation: cancel) }
    #expect(await cancel.waitUntilInstalled())
    await cancel.cancel()
    await #expect(throws: DatabaseError.self) { try await task.value }
    let result = try await db.execute("SELECT 42;")
    #expect(result.results[0].rows[0][0] == "42")
    await db.close()
}

@Test func metadataQuotesUnusualIdentifiers() async throws {
    let db = DatabaseSession(profile: ConnectionProfile(kind: .sqlite, database: ":memory:"))
    _ = try await db.execute("CREATE TABLE \"odd\"\"name\" (\"strange column\" TEXT);")
    let objects = try await db.objects()
    #expect(objects.first?.name == "odd\"name")
    #expect(objects.first?.qualifiedName == "\"main\".\"odd\"\"name\"")
    #expect(objects.first?.columns == [DatabaseColumn(name: "strange column", type: "TEXT")])
    await db.close()
}

@Test func csvPreservesSpecialCharacters() {
    let result = QueryResult(columns: ["value"], rows: [["hello,\"world\"\nnext"], [nil], [""]], totalRows: 3)
    #expect(result.csv() == "\"value\"\r\n\"hello,\"\"world\"\"\nnext\"\r\n\r\n\"\"\r\n")
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["DATADRIP_TEST_POSTGRES"] != nil))
func postgresStreamingTransactionsCancellationAndCopyRecovery() async throws {
    let configuration = try #require(ProcessInfo.processInfo.environment["DATADRIP_TEST_POSTGRES"])
    let settings = try JSONDecoder().decode(PostgresTestSettings.self, from: Data(configuration.utf8))
    let db = DatabaseSession(profile: ConnectionProfile(host: settings.host, port: settings.port,
        database: settings.database, username: settings.username, sslMode: settings.sslmode), libraryPaths: settings.libraryPaths)
    let batch = try await db.execute("SELECT generate_series(1,1000) AS n; SELECT NULL::text AS n, ''::text AS empty;", limit: 10)
    #expect(batch.results.count == 2)
    #expect(batch.results[0].totalRows == 1000)
    #expect(batch.results[0].rows.count == 10)
    #expect(batch.results[1].rows[0] == [nil, ""])
    let begin = try await db.execute("BEGIN; CREATE TEMP TABLE t(n int); INSERT INTO t VALUES(3);")
    #expect(begin.transaction == .active)
    await #expect(throws: DatabaseError.self) { try await db.execute("SELECT missing_column;") }
    #expect(await db.transactionState() == .failed)
    let rollback = try await db.execute("ROLLBACK; SELECT 7;")
    #expect(rollback.transaction == .idle)
    let cancel = QueryCancellation()
    let task = Task { try await db.execute("SELECT pg_sleep(10);", cancellation: cancel) }
    #expect(await cancel.waitUntilInstalled())
    await cancel.cancel()
    await #expect(throws: DatabaseError.self) { try await task.value }
    #expect(try await db.execute("SELECT 9;").results[0].rows[0][0] == "9")
    await #expect(throws: DatabaseError.self) { try await db.execute("COPY (SELECT 1) TO STDOUT;") }
    #expect(try await db.execute("SELECT 10;").results[0].rows[0][0] == "10")
    _ = try await db.execute("CREATE TABLE datadrip_metadata (id int, label text);")
    let objects = try await db.objects()
    #expect(objects.contains { $0.name == "datadrip_metadata" && $0.columns.count == 2 })
    let databaseName = "data'drip\\db"
    let roleName = "role'drip\\user"
    _ = try await db.execute("CREATE ROLE \(SQLText.quoteIdentifier(roleName)) LOGIN;")
    _ = try await db.execute("CREATE DATABASE \(SQLText.quoteIdentifier(databaseName));")
    let quoted = DatabaseSession(profile: ConnectionProfile(host: settings.host, port: settings.port,
        database: databaseName, username: roleName, sslMode: settings.sslmode),
        password: "p'ass\\ word dbname=wrong", libraryPaths: settings.libraryPaths)
    let identity = try await quoted.execute("SELECT current_database(), current_user;")
    #expect(identity.results.first?.rows.first == [databaseName, roleName])
    await quoted.close()
    await db.close()
}

private struct PostgresTestSettings: Decodable {
    let host: String
    let port: String
    let database: String
    let username: String
    let sslmode: String
    let libraryPaths: [String]
}

@Test func tsvRespectsRowAndColumnCopyScopes() {
    let result = QueryResult(columns: ["id", "name", "note"], rows: [["1", "Alice", nil], ["2", "", "NULL"]], totalRows: 2)
    #expect(result.tsv() == "id\tname\tnote\n1\tAlice\tNULL\n2\t\tNULL")
    #expect(result.tsv(rowIndices: [1], columnIndices: [2, 0]) == "note\tid\nNULL\t2")
}
