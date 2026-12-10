namespace DataDrip.Core;

/// Owns a console's session and execution lifetime independently of its editor control.
public sealed class ConsoleDocument : IDisposable
{
    private readonly QueryDraft draft;
    private DatabaseSession? session;
    private CancellationTokenSource? cancellation;
    private bool closed;
    internal ConsoleDocument(ConnectionAccess connection, QueryDraft draft)
    {
        Connection = connection;
        this.draft = draft;
        Sql = draft.Sql;
    }

    public ConnectionAccess Connection { get; }
    public Guid Id => draft.Id;
    public string Title => draft.Title;
    public string Sql { get; set; }
    public QueryDraft Snapshot => draft with { Sql = Sql };
    public bool IsRunning => cancellation is not null;
    public bool IsClosed => closed;
    public Execution? Execution { get; private set; }
    public string Message { get; private set; } = "Ready. Run selected SQL or the entire editor with Ctrl+Enter.";

    /// Captures the submitted SQL before awaiting; editor changes cannot alter the running command or history entry.
    internal async Task<HistoryEntry?> RunAsync(string sql)
    {
        if (closed || IsRunning || string.IsNullOrWhiteSpace(sql)) return null;
        using var operation = new CancellationTokenSource();
        cancellation = operation;
        Message = "Running...";
        var outcome = "Completed";
        try
        {
            Execution = await Connection.UseCredentialsAsync(password =>
            {
                session ??= new DatabaseSession(Connection.Profile, password);
                return Task.Run(() => session.ExecuteAsync(sql, operation.Token));
            });
            Message = $"Completed in {Execution.Elapsed.TotalMilliseconds:N0} ms. {Execution.Results.Sum(r => r.TotalRows):N0} rows returned."
                + (Execution.AffectedRows >= 0 ? $" {Execution.AffectedRows:N0} rows affected." : "")
                + " Auto-commit applies unless you use BEGIN / COMMIT / ROLLBACK.";
        }
        catch (OperationCanceledException) when (operation.IsCancellationRequested)
        {
            outcome = "Cancelled";
            Execution = null;
            Message = "Query cancelled. Check transaction state before continuing.";
        }
        catch (Exception error)
        {
            outcome = "Failed";
            Execution = null;
            Message = error.Message;
            if (error is DatabaseAuthenticationException) { session?.Dispose(); session = null; }
        }
        finally { cancellation = null; }
        return new(DateTimeOffset.Now, Connection.Profile.Id, Connection.Profile.Name, sql, outcome);
    }

    public void Stop() => cancellation?.Cancel();

    public bool TryClose()
    {
        if (IsRunning) return false;
        Dispose();
        return true;
    }

    public void Dispose()
    {
        if (closed) return;
        closed = true;
        Stop();
        session?.Dispose();
    }
}
