import Foundation
import DataDripCore

extension ConnectionProfile {
    /// Save and Test use the same configuration rules before either touches credentials or a database.
    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DatabaseError("Enter a connection name.") }
        guard !database.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DatabaseError("Enter a database name or file path.") }
    }
}

/// Credential policy and driver configuration are shared by consoles, catalog requests, and connection tests.
@MainActor final class SessionFactory {
    private var passwords: [UUID: String] = [:]
    private let libraryPaths: [String]

    init(libraryPaths: [String]? = nil) {
        self.libraryPaths = libraryPaths ?? Bundle.main.privateFrameworksURL.map {
            [$0.appendingPathComponent("libpq.5.dylib").path]
        } ?? []
    }

    func savedPassword(for id: UUID) throws -> String { try Credentials.read(id) }

    /// Leaving Remember off must not delete a previously saved Keychain password.
    func saveCredentials(for profile: ConnectionProfile, password: String, remember: Bool) throws {
        if remember && profile.kind == .postgres { try Credentials.save(password, for: profile.id) }
        passwords[profile.id] = password
    }

    /// A session-only password takes precedence over an older saved credential for the same source.
    func makeSession(for profile: ConnectionProfile) throws -> DatabaseSession {
        try profile.validate()
        let secret = try passwords[profile.id] ?? (profile.kind == .postgres ? savedPassword(for: profile.id) : "")
        return DatabaseSession(profile: profile, password: secret, libraryPaths: libraryPaths)
    }

    /// Testing a draft must never save its supplied password.
    func test(_ profile: ConnectionProfile, password: String) async throws {
        try profile.validate()
        let session = DatabaseSession(profile: profile, password: password, libraryPaths: libraryPaths)
        do {
            try await session.connect()
            await session.close()
        } catch {
            await session.close()
            throw error
        }
    }

    /// Catalog refresh cannot commit or roll back a console transaction, so it uses a separate connection.
    func objects(for profile: ConnectionProfile) async throws -> [DatabaseObject] {
        let session = try makeSession(for: profile)
        do {
            let objects = try await session.objects()
            await session.close()
            return objects
        } catch {
            await session.close()
            throw error
        }
    }
}

/// Catalog availability is distinct from a live console connection, and request identity rejects stale refreshes.
enum CatalogState {
    case loading(request: UUID, previous: [DatabaseObject]?)
    case loaded([DatabaseObject])
    case failed(String, previous: [DatabaseObject]?)

    var objects: [DatabaseObject]? {
        switch self {
        case .loading(_, let previous), .failed(_, let previous): previous
        case .loaded(let objects): objects
        }
    }
    var isLoading: Bool { if case .loading = self { true } else { false } }
    var requestID: UUID? { if case .loading(let request, _) = self { request } else { nil } }
    var error: String? { if case .failed(let error, _) = self { error } else { nil } }
}
