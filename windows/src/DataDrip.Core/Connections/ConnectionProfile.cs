namespace DataDrip.Core;

public enum DatabaseKind { SQLite, PostgreSQL }

public sealed record ConnectionProfile
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public string Name { get; init; } = "SQLite";
    public DatabaseKind Kind { get; init; }
    public string Database { get; init; } = "";
    public string Host { get; init; } = "localhost";
    public int Port { get; init; } = 5432;
    public string Username { get; init; } = "postgres";
    public string SslMode { get; init; } = "Prefer";
    public static IReadOnlyList<string> SslModes { get; } = Array.AsReadOnly(new[] { "Disable", "Prefer", "Require", "VerifyCA", "VerifyFull" });
    public static ConnectionProfile PostgreSQLDefaults => new() { Name = "PostgreSQL", Kind = DatabaseKind.PostgreSQL, Database = "postgres" };

    /// Kind-specific validation is shared by connection entry and workspace recovery.
    public string? ValidationError()
    {
        if (Id == Guid.Empty || !Enum.IsDefined(Kind)) return "Invalid connection identity or database type.";
        if (string.IsNullOrWhiteSpace(Name) || string.IsNullOrWhiteSpace(Database)) return "Enter a name and database.";
        if (Kind == DatabaseKind.SQLite) return null;
        if (string.IsNullOrWhiteSpace(Host) || string.IsNullOrWhiteSpace(Username)) return "Enter a host and username.";
        if (Port is < 1 or > 65535) return "Enter a port between 1 and 65535.";
        if (!SslModes.Contains(SslMode, StringComparer.OrdinalIgnoreCase)) return "Choose a supported SSL mode.";
        return null;
    }
}

