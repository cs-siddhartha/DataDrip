namespace DataDrip.Core.Checks;

internal static class DatabaseChecks
{
    public static async Task RunAsync(string directory)
    {
        var profile = await DemoDatabase.PrepareAsync(directory);
        await SQLiteWorkload.PrepareAsync(profile);
        using var session = new DatabaseSession(profile);
        var catalog = await DatabaseCatalog.LoadAsync(profile);
        Check.True(catalog.Single(t => t.Name == "customer_orders").Columns.SequenceEqual(new[] { "name  TEXT", "orders  ", "revenue  " }), "SQLite view column metadata");
        var result = (await session.ExecuteAsync("SELECT NULL AS value, '' AS value, 'a,b' AS comma, 'a\"b' AS quote, 'line' || char(10) || 'two' AS multiline;")).Results.Single();
        Check.True(result.Columns.SequenceEqual(new[] { "value", "value", "comma", "quote", "multiline" }), "Duplicate result column names");
        Check.True(result.Rows.Single()[0] is null && result.Rows.Single()[1] == "", "SQL NULL differs from empty text");
        Check.True(result.ToCsv() == "\"value\",\"value\",\"comma\",\"quote\",\"multiline\"\r\n,\"\",\"a,b\",\"a\"\"b\",\"line\ntwo\"\r\n", "CSV exact quoting, NULL and line endings");

        await session.ExecuteAsync("BEGIN; INSERT INTO customers VALUES(99,'Rollback',NULL,NULL); ROLLBACK;");
        Check.True((await session.ExecuteAsync("SELECT COUNT(*) FROM customers WHERE id=99;")).Results[0].Rows[0][0] == "0", "SQLite transaction rollback");
        var large = await session.ExecuteAsync("WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<750) SELECT x FROM n; INSERT INTO orders VALUES(99,1,1,'test'); SELECT COUNT(*) FROM orders WHERE id=99;");
        Check.True(large.Results[0].Rows.Count == DatabaseSession.RowLimit && large.Results[0].TotalRows == 750 && large.Results[0].Truncated && large.Results[0].Rows[0][0] == "1" && large.Results[0].Rows[^1][0] == DatabaseSession.RowLimit.ToString(), "Bounded preview retains the first rows");
        Check.True(large.Results.Count == 2 && large.Results[^1].Rows[0][0] == "1", "Script continues after preview fills");
        var command = await session.ExecuteAsync("UPDATE orders SET status='checked' WHERE id IN (1,2);");
        Check.True(command.Results.Count == 0 && command.AffectedRows == 2, "Command-only execution has affected count and no fake result");
        var trailing = await session.ExecuteAsync("SELECT 1; UPDATE orders SET status='checked' WHERE id IN (1,2,3);");
        Check.True(trailing.Results.Count == 1 && trailing.AffectedRows == 3, "Trailing DML count belongs to complete execution");

        await session.ExecuteAsync("CREATE TABLE \"odd\"\"name\" (\"a'b\" TEXT);");
        var metadataSql = string.Join("\n", Enumerable.Range(0, 501).Select(i => $"CREATE TABLE metadata_{i} (id INTEGER);"))
            + "\nCREATE TABLE wide (" + string.Join(',', Enumerable.Range(0, 501).Select(i => $"column_{i} TEXT")) + ");";
        await session.ExecuteAsync(metadataSql);
        catalog = await DatabaseCatalog.LoadAsync(profile);
        Check.True(catalog.Single(t => t.Name == "odd\"name").Columns.SequenceEqual(new[] { "a'b  TEXT" }), "Quoted catalog objects preserve columns");
        Check.True(catalog.Count(t => t.Name.StartsWith("metadata_", StringComparison.Ordinal)) == 501 && catalog.Single(t => t.Name == "wide").Columns.Count == 501, "Catalog objects and columns exceed query preview limit");
        await session.ExecuteAsync("BEGIN; CREATE TABLE uncommitted_table (id INTEGER);");
        Check.True(!(await DatabaseCatalog.LoadAsync(profile)).Any(t => t.Name == "uncommitted_table"), "Catalog uses a separate connection from console transaction");
        await session.ExecuteAsync("ROLLBACK;");

        using (var cancellation = new CancellationTokenSource())
        {
            var query = Task.Run(() => session.ExecuteAsync(SQLiteWorkload.Sql, cancellation.Token));
            Task<Execution>? queued = null;
            try
            {
                await SQLiteWorkload.WaitUntilReadingAsync(profile, query);
                queued = session.ExecuteAsync("SELECT 41;");
            }
            finally { cancellation.Cancel(); }
            await Check.ThrowsAsync<OperationCanceledException>(() => query.WaitAsync(TimeSpan.FromSeconds(5)), "SQLite interrupts a running query with normalized cancellation");
            Check.True((await queued!.WaitAsync(TimeSpan.FromSeconds(5))).Results[0].Rows[0][0] == "41", "Queued execution waits for the interrupted session and then runs");
        }
        Check.True((await session.ExecuteAsync("SELECT 42;")).Results[0].Rows[0][0] == "42", "Session usable after cancellation");
        using var disposed = new DatabaseSession(profile);
        disposed.Dispose();
        await Check.ThrowsAsync<ObjectDisposedException>(() => disposed.ExecuteAsync("SELECT 1;"), "Disposed session rejects future execution");
        await VerifyActiveDisposalAsync(profile);
    }

    private static async Task VerifyActiveDisposalAsync(ConnectionProfile profile)
    {
        using var session = new DatabaseSession(profile);
        var query = Task.Run(() => session.ExecuteAsync(SQLiteWorkload.Sql));
        Task<Execution>? queued = null;
        try
        {
            await SQLiteWorkload.WaitUntilReadingAsync(profile, query);
            queued = session.ExecuteAsync("SELECT 2;");
        }
        finally { session.Dispose(); }
        await Check.ThrowsAsync<OperationCanceledException>(() => query.WaitAsync(TimeSpan.FromSeconds(5)), "Disposing an active session cancels its query safely");
        await Check.ThrowsAsync<OperationCanceledException>(() => queued!.WaitAsync(TimeSpan.FromSeconds(5)), "Disposal cancels queued execution before it can start");
        await Check.ThrowsAsync<ObjectDisposedException>(() => session.ExecuteAsync("SELECT 1;"), "Active session disposal is terminal");
    }
}
