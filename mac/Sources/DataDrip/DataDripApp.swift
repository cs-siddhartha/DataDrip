import SwiftUI

/// The delegate flushes drafts and prevents quitting from silently rolling back an open transaction.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppModel?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model?.persist()
        if model?.hasActiveOperations == true {
            let alert = NSAlert()
            alert.messageText = "Queries or transactions are still active"
            alert.informativeText = "Return to the workspace to stop running queries and commit or roll back transactions."
            alert.addButton(withTitle: "Return to Workspace")
            alert.runModal()
            return .terminateCancel
        }
        return .terminateNow
    }
}

@main
struct DataDripApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    init() { Typography.registerBundledFonts() }

    var body: some Scene {
        Window("DataDrip", id: "workbench") {
            WorkbenchView().environment(model).appAppearance().onAppear { delegate.model = model }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Query Console") { model.newConsole() }.keyboardShortcut("n")
                Button("Open SQL File…") { WorkspaceFiles.openSQL(in: model) }.keyboardShortcut("o")
                Button("Save SQL As…") { WorkspaceFiles.saveSQL(from: model) }.keyboardShortcut("s")
                Button("Reopen Closed Console") { model.reopenClosedConsole() }.keyboardShortcut("t", modifiers: [.command, .shift])
            }
            CommandMenu("Query") {
                Button("Run Selection or Current Statement") { Task { await model.run() } }.keyboardShortcut(.return, modifiers: .command).disabled(model.document?.running != false)
                Button("Run Entire Script") { Task { await model.run(request: .script) } }.keyboardShortcut(.return, modifiers: [.command, .shift]).disabled(model.document?.running != false)
                Button("Stop") { model.stop() }.disabled(model.document?.running != true)
                Divider()
                Button("Export Fetched Rows as CSV…") { WorkspaceFiles.exportCSV(from: model) }.disabled(model.document?.currentResult?.columns.isEmpty != false)
            }
            CommandGroup(after: .sidebar) {
                Button("Toggle Database Explorer") { model.showExplorer.toggle() }.keyboardShortcut("1")
                Button("Toggle Database Output") { model.toggleOutput() }.keyboardShortcut("8")
            }
        }
        Window("Data Sources", id: "connections") { ConnectionView().environment(model).appAppearance() }.defaultSize(width: 900, height: 600)
        Window("Query History", id: "history") { HistoryView().environment(model).appAppearance() }.defaultSize(width: 820, height: 540)
        Settings { AppSettingsView().appAppearance() }
    }
}
