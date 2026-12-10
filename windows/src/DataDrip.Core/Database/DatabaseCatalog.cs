namespace DataDrip.Core;

public static class DatabaseCatalog
{
    /// Loads schema on its own connection so browsing cannot join or disturb a console transaction.
    public static async Task<IReadOnlyList<DatabaseObject>> LoadAsync(ConnectionProfile profile, string password = "", CancellationToken cancellation = default)
    {
        using var driver = DatabaseDriver.Create(profile, password);
        try
        {
            await driver.OpenAsync(cancellation);
            using var registration = driver.RegisterCancellation(cancellation);
            return await driver.ReadCatalogAsync(cancellation);
        }
        catch (Exception error) when (cancellation.IsCancellationRequested)
        {
            throw new OperationCanceledException("Catalog loading was cancelled.", error, cancellation);
        }
    }
}
