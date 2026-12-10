using System.Diagnostics;
using Microsoft.Data.Sqlite;
using SQLitePCL;

namespace DataDrip.Core.Checks;

internal static class SQLiteWorkload
{
    public const string Sql = "WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<100000000) SELECT SUM(x) FROM n, customers WHERE customers.id=1;";

    // Rollback-journal locking is a prerequisite of the external read-lock observation, not an app journal-mode policy.
    public static async Task PrepareAsync(ConnectionProfile profile)
    {
        using var session = new DatabaseSession(profile);
        var execution = await session.ExecuteAsync("PRAGMA journal_mode=DELETE;");
        if (execution.Results.Single().Rows.Single()[0] != "delete")
            throw new InvalidOperationException("The cancellation fixture requires rollback-journal locking.");
    }

    /// An external exclusive-lock probe confirms SQLite is reading before cancellation, without production test hooks.
    public static async Task WaitUntilReadingAsync(ConnectionProfile profile, Task query)
    {
        using var probe = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = profile.Database, Pooling = false }.ToString());
        await probe.OpenAsync();
        var handle = probe.Handle ?? throw new InvalidOperationException("Probe failed to open.");
        raw.sqlite3_busy_timeout(handle, 0);
        var watch = Stopwatch.StartNew();
        while (watch.Elapsed < TimeSpan.FromSeconds(10))
        {
            if (query.IsCompleted)
            {
                await query;
                throw new InvalidOperationException("Long query completed before a database read lock was observed.");
            }
            var code = raw.sqlite3_exec(handle, "BEGIN EXCLUSIVE;");
            if (code is raw.SQLITE_BUSY or raw.SQLITE_LOCKED) return;
            if (code != raw.SQLITE_OK) throw new InvalidOperationException($"SQLite lock probe failed: {code}.");
            if (raw.sqlite3_exec(handle, "ROLLBACK;") != raw.SQLITE_OK) throw new InvalidOperationException("SQLite lock probe could not roll back.");
            await Task.Delay(10);
        }
        throw new TimeoutException("The long query did not begin reading within 10 seconds.");
    }
}
