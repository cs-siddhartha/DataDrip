namespace DataDrip.Core.Checks;

internal static class PostgreSQLChecks
{
    /// Only an explicitly supplied test server is used; each run removes its unique schema in finally.
    public static async Task RunAsync()
    {
        var host = Environment.GetEnvironmentVariable("DATADRIP_TEST_PG_HOST");
        if (string.IsNullOrEmpty(host)) { Console.WriteLine("SKIP: PostgreSQL integration (set DATADRIP_TEST_PG_HOST)"); return; }
        var profile = new ConnectionProfile
        {
            Name = "Integration", Kind = DatabaseKind.PostgreSQL, Host = host,
            Port = int.Parse(Environment.GetEnvironmentVariable("DATADRIP_TEST_PG_PORT") ?? "5432"),
            Username = Environment.GetEnvironmentVariable("DATADRIP_TEST_PG_USER") ?? "postgres",
            Database = Environment.GetEnvironmentVariable("DATADRIP_TEST_PG_DATABASE") ?? "postgres", SslMode = "Disable"
        };
        var password = Environment.GetEnvironmentVariable("DATADRIP_TEST_PG_PASSWORD") ?? "";
        using var session = new DatabaseSession(profile, password);
        var schema = "datadrip_check_" + Guid.NewGuid().ToString("N");
        var quoted = DatabaseObject.Quote(schema);
        try
        {
            await session.ExecuteAsync($"CREATE SCHEMA {quoted}; CREATE TABLE {quoted}.\"odd\"\"table\" (id int, value text);");
            var catalog = await DatabaseCatalog.LoadAsync(profile, password);
            Check.True(catalog.Single(t => t.Schema == schema && t.Name == "odd\"table").Columns.SequenceEqual(new[] { "id  integer", "value  text" }), "PostgreSQL quoted object column metadata");
            var result = await session.ExecuteAsync("SELECT NULL::text, ''::text; SELECT 42;");
            Check.True(result.Results.Count == 2 && result.Results[0].Rows[0][0] is null && result.Results[0].Rows[0][1] == "" && result.Results[1].Rows[0][0] == "42", "PostgreSQL multiple results and NULL");
            await session.ExecuteAsync($"BEGIN; INSERT INTO {quoted}.\"odd\"\"table\" VALUES(1,'pending'); ROLLBACK;");
            Check.True((await session.ExecuteAsync($"SELECT COUNT(*) FROM {quoted}.\"odd\"\"table\";")).Results[0].Rows[0][0] == "0", "PostgreSQL transaction rollback");
            var command = await session.ExecuteAsync($"INSERT INTO {quoted}.\"odd\"\"table\" VALUES (1,'first'),(2,'second');");
            Check.True(command.Results.Count == 0 && command.AffectedRows == 2, "PostgreSQL command-only affected rows");
            var trailing = await session.ExecuteAsync($"SELECT 1; UPDATE {quoted}.\"odd\"\"table\" SET value='updated';");
            Check.True(trailing.Results.Count == 1 && trailing.AffectedRows == 2, "PostgreSQL trailing DML affected rows");
            using var cancellation = new CancellationTokenSource(TimeSpan.FromMilliseconds(200));
            await Check.ThrowsAsync<OperationCanceledException>(() => session.ExecuteAsync("SELECT pg_sleep(30);", cancellation.Token).WaitAsync(TimeSpan.FromSeconds(5)), "PostgreSQL normalized cancellation");
            Check.True((await session.ExecuteAsync("SELECT 7;")).Results[0].Rows[0][0] == "7", "PostgreSQL session recovers after cancellation");

            var rejectedProfile = profile with { Id = Guid.NewGuid(), Username = "datadrip_missing_" + Guid.NewGuid().ToString("N") };
            var rejected = new ConnectionAccess(rejectedProfile);
            rejected.RememberPassword("rejected");
            await Check.ThrowsAsync<DatabaseAuthenticationException>(() => rejected.LoadCatalogAsync(), "Catalog exposes stable authentication failure");
            Check.True(!rejected.HasCredentials, "Catalog authentication failure invalidates remembered credentials");
            using var workbench = new Workbench(new());
            var rejectedConsoleConnection = workbench.AddConnection(rejectedProfile, "rejected");
            var console = workbench.AddConsole(rejectedConsoleConnection);
            await workbench.RunAsync(console, "SELECT 1;");
            Check.True(!rejectedConsoleConnection.HasCredentials && workbench.History[0].Outcome == "Failed" && console.Execution is null, "Console authentication failure invalidates credentials and records failure");
        }
        finally { await session.ExecuteAsync($"DROP SCHEMA IF EXISTS {quoted} CASCADE;"); }
    }
}
