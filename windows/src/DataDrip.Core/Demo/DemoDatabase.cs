namespace DataDrip.Core;

public static class DemoDatabase
{
    public static string StarterSql => $"SELECT id, name, email, city\nFROM customers\nORDER BY id\nLIMIT {DatabaseSession.RowLimit};";

    /// Creates only the app-owned sample database; opening saved connections never runs sample SQL.
    public static async Task<ConnectionProfile> PrepareAsync(string directory)
    {
        Directory.CreateDirectory(directory);
        var profile = new ConnectionProfile { Name = "Demo SQLite", Database = Path.Combine(directory, "demo.sqlite") };
        using var session = new DatabaseSession(profile);
        await session.ExecuteAsync("""
            CREATE TABLE IF NOT EXISTS customers (id INTEGER PRIMARY KEY, name TEXT NOT NULL, email TEXT, city TEXT);
            CREATE TABLE IF NOT EXISTS orders (id INTEGER PRIMARY KEY, customer_id INTEGER REFERENCES customers(id), total REAL, status TEXT);
            INSERT OR IGNORE INTO customers VALUES
              (1,'Emma Wilson','emma@example.com','London'),(2,'Liam Chen','liam@example.com','San Francisco'),
              (3,'Olivia Patel','olivia@example.com','Bengaluru'),(4,'Noah Kim',NULL,'Tokyo');
            INSERT OR IGNORE INTO orders VALUES (1,1,149.00,'shipped'),(2,2,79.00,'pending'),(3,1,89.00,'delivered');
            CREATE VIEW IF NOT EXISTS customer_orders AS SELECT c.name, COUNT(o.id) AS orders, COALESCE(SUM(o.total),0) AS revenue
              FROM customers c LEFT JOIN orders o ON c.id=o.customer_id GROUP BY c.id;
            """);
        return profile;
    }
}
