using System.Text.Json;

namespace DataDrip.Core.Checks;

internal static class WorkspaceChecks
{
    public static async Task RunAsync(string directory)
    {
        var profile = await DemoDatabase.PrepareAsync(directory);
        var store = new WorkspaceStore(directory);
        var first = new QueryDraft(Guid.NewGuid(), profile.Id, "Console 1", "SELECT 'first';");
        var selected = new QueryDraft(Guid.NewGuid(), profile.Id, "Console 2", "INSERT INTO customers VALUES(99,'must not run',NULL,NULL);");
        store.Save(new() { Connections = [profile], Drafts = [first, selected], SelectedDraft = selected.Id });
        var restored = store.Load();
        using (var workbench = new Workbench(restored))
        {
            Check.True(workbench.Documents.Select(d => d.Snapshot).SequenceEqual(new[] { first, selected }) && workbench.SelectedDocumentId == selected.Id, "Workspace restores drafts and selected console");
            using var session = new DatabaseSession(profile);
            Check.True((await session.ExecuteAsync("SELECT COUNT(*) FROM customers WHERE id=99;")).Results[0].Rows[0][0] == "0", "Restoring drafts does not execute SQL");
            workbench.Documents[1].Sql = "SELECT 'edited';";
            store.Save(workbench.Snapshot());
            Check.True(store.Load().Drafts[1].Sql == "SELECT 'edited';", "Workspace snapshot persists edited SQL");
        }
        var invalidDocuments = new[] { "invalid", "null", "{\"Connections\":null}", JsonSerializer.Serialize(new Workspace { Connections = [profile, profile] }) };
        foreach (var invalid in invalidDocuments)
        {
            File.WriteAllText(Path.Combine(directory, "workspace.json"), invalid);
            var recovered = store.Load();
            Check.True(recovered.Connections.Count == 0 && Directory.GetFiles(directory, "*.invalid-*").Any(path => File.ReadAllText(path) == invalid), "Invalid workspace preserves original bytes: " + invalid[..Math.Min(invalid.Length, 20)]);
        }
        var backups = Directory.GetFiles(directory, "*.invalid-*").Select(File.ReadAllText).ToArray();
        Check.True(backups.Length == invalidDocuments.Length && invalidDocuments.All(invalid => backups.Count(backup => backup == invalid) == 1), "Rapid recovery retains every distinct original backup");
        Check.True((profile with { Port = 0, SslMode = "invalid" }).ValidationError() is null, "SQLite ignores PostgreSQL-only fields");
        Check.True((ConnectionProfile.PostgreSQLDefaults with { Port = 0 }).ValidationError() is not null, "PostgreSQL validates port at shared boundary");
        var entries = Enumerable.Range(0, Workbench.HistoryLimit + 5).Select(i => new HistoryEntry(DateTimeOffset.UtcNow, profile.Id, profile.Name, $"SELECT {i};", "Completed")).ToList();
        using var bounded = new Workbench(new() { Connections = [profile], History = entries });
        Check.True(bounded.History.Count == Workbench.HistoryLimit && bounded.History[0] == entries[0] && bounded.History[^1] == entries[Workbench.HistoryLimit - 1], "History recovery retains newest bounded entries");
        var document = bounded.AddConsole(bounded.Connections[0]);
        await bounded.RunAsync(document, "SELECT 999;");
        Check.True(bounded.History.Count == Workbench.HistoryLimit && bounded.History[0].Sql == "SELECT 999;" && bounded.History[^1] == entries[Workbench.HistoryLimit - 2], "New execution evicts oldest retained history entry");
    }
}
