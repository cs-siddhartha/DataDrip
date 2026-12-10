namespace DataDrip.Core;

public sealed record HistoryEntry(DateTimeOffset Time, Guid ConnectionId, string ConnectionName, string Sql, string Outcome);
