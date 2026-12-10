namespace DataDrip.Core;

/// Owns workspace membership and snapshots; WPF controls display documents rather than storing application state.
public sealed class Workbench : IDisposable
{
    public const int HistoryLimit = 200;
    private bool disposed;
    private readonly List<ConnectionAccess> connections = [];
    private readonly List<ConsoleDocument> documents = [];
    private readonly List<HistoryEntry> history = [];
    public IReadOnlyList<ConnectionAccess> Connections => connections.AsReadOnly();
    public IReadOnlyList<ConsoleDocument> Documents => documents.AsReadOnly();
    public IReadOnlyList<HistoryEntry> History => history.AsReadOnly();
    public Guid? SelectedDocumentId { get; set; }
    public bool HasRunningQueries => documents.Any(document => document.IsRunning);

    public Workbench(Workspace workspace)
    {
        connections.AddRange(workspace.Connections.Select(profile => new ConnectionAccess(profile)));
        foreach (var draft in workspace.Drafts)
            if (connections.FirstOrDefault(c => c.Profile.Id == draft.ConnectionId) is { } connection)
                documents.Add(new(connection, draft));
        history.AddRange(workspace.History.Take(HistoryLimit));
        SelectedDocumentId = documents.Any(d => d.Id == workspace.SelectedDraft) ? workspace.SelectedDraft : documents.FirstOrDefault()?.Id;
    }

    public ConnectionAccess AddConnection(ConnectionProfile profile, string? password = null)
    {
        ObjectDisposedException.ThrowIf(disposed, this);
        if (profile.ValidationError() is { } error) throw new ArgumentException(error, nameof(profile));
        if (connections.Any(c => c.Profile.Id == profile.Id)) throw new ArgumentException("Connection identity already exists.", nameof(profile));
        var connection = new ConnectionAccess(profile);
        if (password is not null) connection.RememberPassword(password);
        connections.Add(connection);
        return connection;
    }

    public ConsoleDocument AddConsole(ConnectionAccess connection, string sql = "")
    {
        ObjectDisposedException.ThrowIf(disposed, this);
        if (!connections.Contains(connection)) throw new InvalidOperationException("The connection has been removed.");
        var document = new ConsoleDocument(connection, new(Guid.NewGuid(), connection.Profile.Id, $"Console {documents.Count + 1}", sql));
        documents.Add(document); SelectedDocumentId = document.Id;
        return document;
    }

    public async Task RunAsync(ConsoleDocument document, string sql)
    {
        if (disposed || !documents.Contains(document)) return;
        if (await document.RunAsync(sql) is { } entry && !disposed && documents.Contains(document))
        {
            history.Insert(0, entry);
            if (history.Count > HistoryLimit) history.RemoveRange(HistoryLimit, history.Count - HistoryLimit);
        }
    }

    public bool CloseConsole(ConsoleDocument document)
    {
        if (!documents.Contains(document) || !document.TryClose()) return false;
        documents.Remove(document);
        if (SelectedDocumentId == document.Id) SelectedDocumentId = documents.LastOrDefault()?.Id;
        return true;
    }

    public bool RemoveConnection(ConnectionAccess connection)
    {
        var owned = documents.Where(document => document.Connection == connection).ToArray();
        if (owned.Any(document => document.IsRunning)) return false;
        foreach (var document in owned) CloseConsole(document);
        return connections.Remove(connection);
    }

    public Workspace Snapshot() => new()
    {
        Connections = connections.Select(c => c.Profile).ToList(),
        Drafts = documents.Select(d => d.Snapshot).ToList(), History = history.ToList(), SelectedDraft = SelectedDocumentId
    };

    public void StopQueries() { foreach (var document in documents) document.Stop(); }
    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        foreach (var document in documents) document.Dispose();
    }
}
