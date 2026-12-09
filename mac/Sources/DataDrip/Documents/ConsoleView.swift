import SwiftUI
import DataDripCore

struct ConsoleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(AppPreferences.editorFontSizeKey) private var fontSize = Typography.defaultCodeSize
    @Bindable var document: QueryDocument

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                iconButton("Run Selection or Current Statement (⌘↩)", "play", color: .green) { Task { await model.run(document) } }.disabled(document.running)
                iconButton("Query History", "clock") { openWindow(id: "history") }
                Menu {
                    Button("Run Entire Script") { Task { await model.run(document, request: .script) } }.disabled(document.running)
                    Button("Save SQL…") { WorkspaceFiles.saveSQL(from: model) }
                    Button("Select All") { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
                Rectangle().fill(Palette.rule).frame(width: 1, height: 18)
                Text("Tx: \(document.transaction.displayName)").font(.system(size: 11)).foregroundStyle(!document.hasTransaction ? Color.secondary : Color.orange)
                iconButton("Stop Query", "stop.fill", color: document.running ? .orange : .secondary) { model.stop() }.disabled(!document.running)
                Spacer()
                Text(model.profile(document.connectionID)?.name ?? "").font(.system(size: 11)).lineLimit(1)
                Image(systemName: "cylinder.split.1x2").foregroundStyle(.secondary)
            }.padding(.horizontal, 10).frame(height: 33)
            rule
            SQLTextView(text: $document.sql, selection: $document.selection, fontSize: fontSize,
                        completions: (model.catalogs[document.connectionID]?.objects ?? []).flatMap { [$0.name] + $0.columns.map(\.name) },
                        onRun: { request in Task { await model.run(document, request: request) } })
                .id(document.id)
        }
    }
}
