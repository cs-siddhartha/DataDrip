namespace DataDrip.Core.Checks;

internal static class Check
{
    public static int Count { get; private set; }

    public static void True(bool condition, string name)
    {
        if (!condition) throw new InvalidOperationException(name);
        Count++;
        Console.WriteLine($"PASS: {name}");
    }

    public static async Task ThrowsAsync<T>(Func<Task> operation, string name) where T : Exception
    {
        try { await operation(); }
        catch (T) { True(true, name); return; }
        throw new InvalidOperationException($"{name}: expected {typeof(T).Name}.");
    }
}
