import AppKit
import UniformTypeIdentifiers

/// File dialogs are an app boundary; selecting a path does not become part of document/session state.
@MainActor enum WorkspaceFiles {
    /// Opening a file creates a recoverable draft; executing its SQL remains an explicit action.
    static func openSQL(in model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let sql = try String(contentsOf: url, encoding: .utf8)
            model.newConsole(sql: sql, title: url.lastPathComponent)
        } catch { model.notice = error.localizedDescription }
    }

    /// Save As writes a portable SQL file while recovery continues to use the local workspace.
    static func saveSQL(from model: AppModel) {
        guard let document = model.document else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = document.title.hasSuffix(".sql") ? document.title : document.title + ".sql"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try document.sql.write(to: url, atomically: true, encoding: .utf8)
            document.title = url.lastPathComponent
            model.persist()
        } catch { model.notice = error.localizedDescription }
    }

    /// Export contains fetched rows only and must never rerun SQL against the database.
    static func exportCSV(from model: AppModel) {
        guard let result = model.document?.currentResult, !result.columns.isEmpty else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "result.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try result.csv().write(to: url, atomically: true, encoding: .utf8) }
        catch { model.notice = error.localizedDescription }
    }
}
