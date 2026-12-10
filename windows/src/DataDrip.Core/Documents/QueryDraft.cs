namespace DataDrip.Core;

public sealed record QueryDraft(Guid Id, Guid ConnectionId, string Title, string Sql);
