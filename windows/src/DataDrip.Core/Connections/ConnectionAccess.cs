namespace DataDrip.Core;

/// Keeps credentials in memory and invalidates them consistently for console and catalog authentication failures.
public sealed class ConnectionAccess(ConnectionProfile profile)
{
    private string? password;
    public ConnectionProfile Profile { get; } = profile;
    public bool HasCredentials => Profile.Kind == DatabaseKind.SQLite || password is not null;
    public void RememberPassword(string value) => password = value;

    public Task<IReadOnlyList<DatabaseObject>> LoadCatalogAsync(CancellationToken cancellation = default) =>
        UseCredentialsAsync(value => Task.Run(() => DatabaseCatalog.LoadAsync(Profile, value, cancellation), cancellation));

    internal async Task<T> UseCredentialsAsync<T>(Func<string, Task<T>> operation)
    {
        if (!HasCredentials) throw new InvalidOperationException("Enter a password before connecting.");
        var submittedPassword = password;
        try { return await operation(submittedPassword ?? ""); }
        catch (DatabaseAuthenticationException)
        {
            if (password == submittedPassword) password = null;
            throw;
        }
    }
}
