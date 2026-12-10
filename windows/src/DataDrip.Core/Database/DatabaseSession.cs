using System.Diagnostics;

namespace DataDrip.Core;

/// Owns a serialized console connection; disposal cancels work and permanently closes the session.
public sealed class DatabaseSession : IDisposable
{
    private readonly ConnectionProfile profile;
    private readonly string password;
    private readonly SemaphoreSlim gate = new(1, 1);
    private readonly CancellationTokenSource lifetime = new();
    private readonly CancellationToken lifetimeToken;
    private DatabaseDriver? driver;
    private int disposed;
    public const int RowLimit = 500;

    public DatabaseSession(ConnectionProfile profile, string password = "")
    {
        this.profile = profile;
        this.password = password;
        lifetimeToken = lifetime.Token;
    }

    /// Drains every result while bounding retained rows; subsequent statements still run after previews fill.
    public async Task<Execution> ExecuteAsync(string sql, CancellationToken cancellation = default)
    {
        ObjectDisposedException.ThrowIf(Volatile.Read(ref disposed) != 0, this);
        using var operation = CancellationTokenSource.CreateLinkedTokenSource(cancellation, lifetimeToken);
        var token = operation.Token;
        await gate.WaitAsync(token);
        var watch = Stopwatch.StartNew();
        try
        {
            ObjectDisposedException.ThrowIf(Volatile.Read(ref disposed) != 0, this);
            driver ??= DatabaseDriver.Create(profile, password);
            await driver.OpenAsync(token);
            using var registration = driver.RegisterCancellation(token);
            using var command = driver.Connection.CreateCommand();
            command.CommandText = sql;
            command.CommandTimeout = 0;
            using var reader = await command.ExecuteReaderAsync(token);
            var results = new List<QueryResult>();
            do
            {
                var columns = Enumerable.Range(0, reader.FieldCount).Select(reader.GetName).ToArray();
                var rows = new List<string?[]>();
                long count = 0;
                while (await reader.ReadAsync(token))
                {
                    token.ThrowIfCancellationRequested();
                    count++;
                    if (rows.Count < RowLimit)
                        rows.Add(Enumerable.Range(0, reader.FieldCount).Select(i => QueryResult.FormatValue(reader.GetValue(i))).ToArray());
                }
                if (columns.Length > 0) results.Add(new(columns, rows, count));
            } while (await reader.NextResultAsync(token));
            token.ThrowIfCancellationRequested();
            return new(results, watch.Elapsed, reader.RecordsAffected);
        }
        catch (Exception error) when (token.IsCancellationRequested)
        {
            throw new OperationCanceledException("Query execution was cancelled.", error, token);
        }
        finally
        {
            gate.Release();
            CloseIfDisposed();
        }
    }

    // Both disposal and completion attempt cleanup after releasing ownership, covering a dispose/release race.
    private void CloseIfDisposed()
    {
        if (Volatile.Read(ref disposed) == 0 || !gate.Wait(0)) return;
        try { driver?.Dispose(); driver = null; }
        finally { gate.Release(); }
    }

    public void Dispose()
    {
        if (Interlocked.Exchange(ref disposed, 1) != 0) return;
        lifetime.Cancel();
        lifetime.Dispose();
        CloseIfDisposed();
    }
}
