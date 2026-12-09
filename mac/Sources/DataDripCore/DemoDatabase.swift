import Foundation

public enum DemoDatabase {
    public static func profile(at url: URL) -> ConnectionProfile {
        ConnectionProfile(name: "Demo SQLite", kind: .sqlite, database: url.path, isDemo: true)
    }

    public static func starterSQL(limit: Int = QueryResult.defaultRowLimit) -> String {
        "SELECT id, first_name, last_name, email, city, country, created_at\nFROM customers\nORDER BY id\nLIMIT \(max(1, limit));"
    }

    /// The app-owned demo is initialized once; schema and starter SQL live together when its dataset changes.
    public static func prepare(at url: URL) async throws {
        let session = DatabaseSession(profile: profile(at: url))
        let existing = try await session.execute("SELECT name FROM sqlite_master WHERE name='customers';")
        guard existing.results.first?.rows.isEmpty != false else { return }
        _ = try await session.execute("""
        PRAGMA journal_mode=WAL;
        BEGIN;
        CREATE TABLE customers (id INTEGER PRIMARY KEY, first_name TEXT NOT NULL, last_name TEXT NOT NULL,
          email TEXT UNIQUE, city TEXT, country TEXT, created_at TEXT, active INTEGER);
        CREATE TABLE products (id INTEGER PRIMARY KEY, name TEXT NOT NULL, category TEXT, price REAL);
        CREATE TABLE orders (id INTEGER PRIMARY KEY, customer_id INTEGER REFERENCES customers(id),
          product_id INTEGER REFERENCES products(id), quantity INTEGER, total REAL, status TEXT, ordered_at TEXT);
        CREATE VIEW customer_orders AS SELECT c.id, c.first_name || ' ' || c.last_name AS customer,
          c.email, COUNT(o.id) AS orders, ROUND(COALESCE(SUM(o.total),0),2) AS revenue
          FROM customers c LEFT JOIN orders o ON o.customer_id=c.id GROUP BY c.id;
        WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<72)
        INSERT INTO customers SELECT x,
          CASE x%8 WHEN 0 THEN 'Alex' WHEN 1 THEN 'Emma' WHEN 2 THEN 'Liam' WHEN 3 THEN 'Olivia'
            WHEN 4 THEN 'Noah' WHEN 5 THEN 'Ava' WHEN 6 THEN 'Ethan' ELSE 'Mia' END,
          CASE x%6 WHEN 0 THEN 'Chen' WHEN 1 THEN 'Wilson' WHEN 2 THEN 'Patel' WHEN 3 THEN 'Kim'
            WHEN 4 THEN 'Garcia' ELSE 'Brown' END,
          'customer.' || x || '@example.com',
          CASE x%5 WHEN 0 THEN 'London' WHEN 1 THEN 'San Francisco' WHEN 2 THEN 'Bengaluru'
            WHEN 3 THEN 'Tokyo' ELSE 'Berlin' END,
          CASE x%5 WHEN 0 THEN 'UK' WHEN 1 THEN 'US' WHEN 2 THEN 'IN' WHEN 3 THEN 'JP' ELSE 'DE' END,
          datetime('2026-12-01', '-' || x || ' days'), x%7 != 0 FROM n;
        INSERT INTO products VALUES (1,'Mechanical Keyboard','Accessories',149.00),(2,'USB-C Hub','Accessories',79.00),
          (3,'Studio Display','Displays',1299.00),(4,'Desk Lamp','Workspace',89.00),
          (5,'Trackpad','Accessories',129.00),(6,'Monitor Arm','Workspace',119.00);
        WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<180)
        INSERT INTO orders SELECT x, (x%72)+1, (x%6)+1, (x%3)+1,
          ROUND((29.5 + x*3.75)*(x%3+1),2),
          CASE x%4 WHEN 0 THEN 'pending' WHEN 1 THEN 'shipped' ELSE 'delivered' END,
          datetime('2026-12-09', '-' || (x%40) || ' days') FROM n;
        COMMIT;
        """)
    }
}
