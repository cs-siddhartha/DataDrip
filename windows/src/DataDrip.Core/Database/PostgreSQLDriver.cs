using Npgsql;

namespace DataDrip.Core;

internal sealed class PostgreSQLDriver(ConnectionProfile profile, string password) : DatabaseDriver(new NpgsqlConnection(new NpgsqlConnectionStringBuilder
{
    Host = profile.Host,
    Port = profile.Port,
    Database = profile.Database,
    Username = profile.Username,
    Password = password,
    SslMode = Enum.Parse<SslMode>(profile.SslMode, true),
    Timeout = 10,
    CommandTimeout = 0,
    ApplicationName = "DataDrip"
}.ToString()))
{
    protected override string CatalogSql => """
        SELECT t.table_schema AS schema_name, t.table_name AS object_name, t.table_type AS object_kind,
               c.column_name, c.data_type AS column_type
        FROM information_schema.tables AS t
        LEFT JOIN information_schema.columns AS c
          ON c.table_schema=t.table_schema AND c.table_name=t.table_name
        WHERE t.table_schema NOT IN ('pg_catalog','information_schema')
        ORDER BY t.table_schema, t.table_name, c.ordinal_position;
        """;

    public override async Task OpenAsync(CancellationToken cancellation)
    {
        try { await base.OpenAsync(cancellation); }
        catch (PostgresException error) when (error.SqlState.StartsWith("28", StringComparison.Ordinal))
        {
            throw new DatabaseAuthenticationException(error.MessageText, error);
        }
    }
}
