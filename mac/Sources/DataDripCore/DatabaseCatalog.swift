import Foundation

public struct DatabaseColumn: Hashable, Sendable {
    public let name: String
    public let type: String

    public init(name: String, type: String) {
        self.name = name
        self.type = type
    }
}

public struct DatabaseObject: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case table, view }

    public struct ID: Hashable, Sendable {
        public let schema: String
        public let name: String

        public init(schema: String, name: String) {
            self.schema = schema
            self.name = name
        }
    }

    public let schema: String
    public let name: String
    public let kind: Kind
    public let columns: [DatabaseColumn]
    public var id: ID { ID(schema: schema, name: name) }
    public var displayName: String { schema + "." + name }
    public var qualifiedName: String { SQLText.quoteIdentifier(schema) + "." + SQLText.quoteIdentifier(name) }

    public init(schema: String, name: String, kind: Kind, columns: [DatabaseColumn]) {
        self.schema = schema
        self.name = name
        self.kind = kind
        self.columns = columns
    }
}

/// A partial catalog must not masquerade as a complete tree or completion source.
func completeCatalogRows(_ results: [QueryResult]) throws -> [[String?]] {
    guard let result = results.first, !result.columns.isEmpty else {
        throw DatabaseError("The database catalog query did not return column metadata.")
    }
    guard !result.isTruncated else {
        throw DatabaseError("The database catalog exceeds this client's metadata limit. Metadata was not loaded because the result would be incomplete.")
    }
    return result.rows
}
