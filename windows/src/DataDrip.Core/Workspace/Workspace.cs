namespace DataDrip.Core;

public sealed record Workspace
{
    public List<ConnectionProfile> Connections { get; init; } = [];
    public List<QueryDraft> Drafts { get; init; } = [];
    public List<HistoryEntry> History { get; init; } = [];
    public Guid? SelectedDraft { get; init; }

    /// Malformed snapshots are recovered as a whole before any restored state can overwrite the original file.
    public bool IsValid() =>
        Connections is not null && Drafts is not null && History is not null &&
        Connections.All(connection => connection is not null && connection.ValidationError() is null) &&
        Connections.Select(connection => connection.Id).Distinct().Count() == Connections.Count &&
        Drafts.All(draft => draft is not null && draft.Id != Guid.Empty && draft.ConnectionId != Guid.Empty && draft.Title is not null && draft.Sql is not null) &&
        Drafts.Select(draft => draft.Id).Distinct().Count() == Drafts.Count &&
        History.All(entry => entry is not null && entry.ConnectionName is not null && entry.Sql is not null && entry.Outcome is not null);
}
