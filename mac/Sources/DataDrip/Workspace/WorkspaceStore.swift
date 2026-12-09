import Foundation
import DataDripCore

enum WorkspacePolicy {
    static let historyLimit = 200
    static let closedConsoleLimit = 20
}

struct ConsoleDraft: Codable {
    let id: UUID
    let connectionID: UUID
    let title: String
    let sql: String
}

struct WorkspaceSnapshot: Codable {
    var connections: [ConnectionProfile]
    var documents: [ConsoleDraft]
    var selectedDocument: UUID?
    var history: [HistoryEntry]
    var closedDocuments: [ConsoleDraft]?
}

/// The on-disk keys remain compatible with the MVP; failed restoration must preserve the original file.
final class WorkspaceStore {
    let directory: URL
    private let file: URL
    private var canSave = true

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DataDrip", isDirectory: true)
        file = self.directory.appendingPathComponent("workspace.json")
    }

    func load() throws -> WorkspaceSnapshot? {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        do {
            return try JSONDecoder().decode(WorkspaceSnapshot.self, from: Data(contentsOf: file))
        } catch {
            canSave = false
            let backup = directory.appendingPathComponent("workspace-unreadable-\(UUID().uuidString).json")
            do {
                try FileManager.default.copyItem(at: file, to: backup)
                canSave = true
            } catch {
                throw DatabaseError("Could not restore the workspace or preserve its original file: \(error.localizedDescription)")
            }
            throw DatabaseError("Could not restore workspace: \(error.localizedDescription). Original saved as \(backup.lastPathComponent).")
        }
    }

    func save(_ snapshot: WorkspaceSnapshot) throws {
        guard canSave else { throw DatabaseError("The unreadable workspace could not be preserved. Resolve its file permissions before saving.") }
        try JSONEncoder().encode(snapshot).write(to: file, options: [.atomic])
    }
}
