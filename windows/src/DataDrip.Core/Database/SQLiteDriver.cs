using Microsoft.Data.Sqlite;

namespace DataDrip.Core;

internal sealed class SQLiteDriver(ConnectionProfile profile) : DatabaseDriver(new SqliteConnection(new SqliteConnectionStringBuilder
{
    DataSource = profile.Database,
    Mode = SqliteOpenMode.ReadWriteCreate,
    ForeignKeys = true,
    Pooling = false
}.ToString()))
{
    protected override string CatalogSql => """
        SELECT '' AS schema_name, s.name AS object_name, s.type AS object_kind,
               p.name AS column_name, p.type AS column_type
        FROM sqlite_schema AS s LEFT JOIN pragma_table_info(s.name) AS p
        WHERE s.type IN ('table','view') AND s.name NOT LIKE 'sqlite_%'
        ORDER BY s.name, p.cid;
        """;

    // Microsoft.Data.Sqlite's async methods execute synchronously and command.Cancel does not interrupt SQLite.
    public override CancellationTokenRegistration RegisterCancellation(CancellationToken cancellation)
    {
        var handle = ((SqliteConnection)Connection).Handle
            ?? throw new InvalidOperationException("SQLite must be open before cancellation is registered.");
        return cancellation.Register(() => SQLitePCL.raw.sqlite3_interrupt(handle));
    }
}
