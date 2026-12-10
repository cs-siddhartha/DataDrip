namespace DataDrip.Core.Checks;

internal static class DocumentChecks
{
    public static async Task RunAsync(string directory)
    {
        var profile = await DemoDatabase.PrepareAsync(directory);
        await SQLiteWorkload.PrepareAsync(profile);
        using var workbench = new Workbench(new());
        var connection = workbench.AddConnection(profile);
        var first = workbench.AddConsole(connection);
        var second = workbench.AddConsole(connection);
        await workbench.RunAsync(first, "BEGIN; INSERT INTO customers VALUES(99,'Pending',NULL,NULL);");
        await workbench.RunAsync(first, "SELECT COUNT(*) FROM customers WHERE id=99;");
        await workbench.RunAsync(second, "SELECT COUNT(*) FROM customers WHERE id=99;");
        Check.True(first.Execution!.Results[0].Rows[0][0] == "1" && second.Execution!.Results[0].Rows[0][0] == "0", "Console sessions preserve independent transactions");
        await workbench.RunAsync(first, "ROLLBACK;");
        Check.True(workbench.CloseConsole(first), "Idle console can close");
        var count = workbench.History.Count;
        await workbench.RunAsync(first, "INSERT INTO customers VALUES(98,'closed',NULL,NULL);");
        await workbench.RunAsync(second, "SELECT COUNT(*) FROM customers WHERE id=98;");
        Check.True(workbench.History.Count == count + 1 && second.Execution!.Results[0].Rows[0][0] == "0", "Removed console cannot execute or add history");

        var submitted = SQLiteWorkload.Sql + " /* submitted */";
        var query = workbench.RunAsync(second, submitted);
        second.Sql = "SELECT 'edited while running';";
        Check.True(second.IsRunning && !workbench.CloseConsole(second) && !workbench.RemoveConnection(connection), "Busy document prevents close and connection removal");
        try { await SQLiteWorkload.WaitUntilReadingAsync(profile, query); }
        finally { second.Stop(); }
        await query.WaitAsync(TimeSpan.FromSeconds(5));
        Check.True(workbench.History[0].Sql == submitted && workbench.History[0].Outcome == "Cancelled" && second.Snapshot.Sql == "SELECT 'edited while running';", "Running SQL and cancellation history remain independent of editor changes");
        await workbench.RunAsync(second, "SELECT 7;");
        Check.True(second.Execution!.Results[0].Rows[0][0] == "7", "Console runs again after cancellation");
        Check.True(workbench.RemoveConnection(connection) && workbench.Documents.Count == 0 && second.IsClosed, "Connection removal closes its idle documents");
        count = workbench.History.Count;
        await workbench.RunAsync(second, "SELECT 8;");
        Check.True(workbench.History.Count == count, "Removed connection cannot retain executable documents");

        using var shutdown = new Workbench(new());
        var shutdownConnection = shutdown.AddConnection(profile);
        var shutdownDocument = shutdown.AddConsole(shutdownConnection);
        var interrupted = shutdown.RunAsync(shutdownDocument, SQLiteWorkload.Sql);
        try { await SQLiteWorkload.WaitUntilReadingAsync(profile, interrupted); }
        finally { shutdown.Dispose(); }
        await interrupted.WaitAsync(TimeSpan.FromSeconds(5));
        Check.True(shutdownDocument.IsClosed && !shutdown.HasRunningQueries && shutdown.History.Count == 0, "Workspace disposal stops work without publishing late history");
        await shutdown.RunAsync(shutdownDocument, "SELECT 8;");
        Check.True(shutdown.History.Count == 0, "Disposed workspace cannot execute restored document references");
        await Check.ThrowsAsync<ObjectDisposedException>(() => Task.FromResult(shutdown.AddConnection(profile with { Id = Guid.NewGuid() })), "Disposed workspace rejects new connections");
        await Check.ThrowsAsync<ObjectDisposedException>(() => Task.FromResult(shutdown.AddConsole(shutdownConnection)), "Disposed workspace rejects new consoles");
    }
}
