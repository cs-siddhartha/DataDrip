using System.Data;
using System.Data.Common;

namespace DataDrip.Core;

/// Keeps connection ownership, cancellation and catalog conventions at the provider boundary.
internal abstract class DatabaseDriver(DbConnection connection) : IDisposable
{
    public DbConnection Connection { get; } = connection;
    protected abstract string CatalogSql { get; }

    public static DatabaseDriver Create(ConnectionProfile profile, string password) => profile.Kind switch
    {
        DatabaseKind.SQLite => new SQLiteDriver(profile),
        DatabaseKind.PostgreSQL => new PostgreSQLDriver(profile, password),
        _ => throw new ArgumentException("Unsupported database type.", nameof(profile))
    };

    public virtual async Task OpenAsync(CancellationToken cancellation)
    {
        if (Connection.State == ConnectionState.Open) return;
        if (Connection.State != ConnectionState.Closed) Connection.Close();
        await Connection.OpenAsync(cancellation);
    }

    public virtual CancellationTokenRegistration RegisterCancellation(CancellationToken cancellation) => default;

    /// Provider catalog queries project named fields; metadata is never subject to the result preview limit.
    public async Task<IReadOnlyList<DatabaseObject>> ReadCatalogAsync(CancellationToken cancellation)
    {
        using var command = Connection.CreateCommand();
        command.CommandText = CatalogSql;
        command.CommandTimeout = 0;
        using var reader = await command.ExecuteReaderAsync(cancellation);
        var objects = new List<DatabaseObject>();
        var columnsByObject = new Dictionary<(string Schema, string Name), List<string>>();
        var schemaIndex = reader.GetOrdinal("schema_name");
        var nameIndex = reader.GetOrdinal("object_name");
        var kindIndex = reader.GetOrdinal("object_kind");
        var columnIndex = reader.GetOrdinal("column_name");
        var typeIndex = reader.GetOrdinal("column_type");
        while (await reader.ReadAsync(cancellation))
        {
            cancellation.ThrowIfCancellationRequested();
            var key = (Schema: reader.GetString(schemaIndex), Name: reader.GetString(nameIndex));
            if (!columnsByObject.TryGetValue(key, out var columns))
            {
                columns = [];
                columnsByObject.Add(key, columns);
                objects.Add(new(key.Schema, key.Name, reader.GetString(kindIndex), columns));
            }
            if (!reader.IsDBNull(columnIndex))
                columns.Add($"{reader.GetString(columnIndex)}  {(reader.IsDBNull(typeIndex) ? "" : reader.GetString(typeIndex))}");
        }
        return objects;
    }

    public void Dispose() => Connection.Dispose();
}
