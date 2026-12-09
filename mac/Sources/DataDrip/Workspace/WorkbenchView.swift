import SwiftUI
import DataDripCore

struct WorkbenchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            mainToolbar
            VSplitView {
                if !model.outputMaximized {
                    HSplitView {
                        if model.showExplorer { ExplorerView().frame(minWidth: 220, idealWidth: 270, maxWidth: 420) }
                        documentArea.frame(minWidth: 480, maxWidth: .infinity)
                    }
                    .frame(minHeight: 245, idealHeight: 450)
                }
                if model.showOutput || model.outputMaximized {
                    OutputView().frame(minHeight: 180, idealHeight: 285)
                }
            }
            .padding(.horizontal, 7).padding(.bottom, 5)
            statusBar
        }
        .background(Palette.chrome)
        .frame(minWidth: 1024, minHeight: 680)
        .task { await model.start() }
        .alert("DataDrip", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        } message: { Text(model.notice ?? "") }
    }

    private var mainToolbar: some View {
        HStack(spacing: 12) {
            Image(systemName: "externaldrive.fill").foregroundStyle(Palette.accent)
            Text("DataDrip").fontWeight(.semibold)
            Text("Workspace").foregroundStyle(.secondary)
            Spacer()
            iconButton("Database Explorer", "cylinder.split.1x2", active: model.showExplorer) { model.showExplorer.toggle() }
            iconButton("Database Output", "tablecells", active: model.showOutput) { model.toggleOutput() }
            iconButton("Connections", "externaldrive.badge.plus") { openWindow(id: "connections") }
            Spacer()
            iconButton("Open SQL File", "folder") { WorkspaceFiles.openSQL(in: model) }
            iconButton("Query History", "clock.arrow.circlepath") { openWindow(id: "history") }
            iconButton("Settings", "gearshape") { openSettings() }
        }
        .padding(.leading, 82).padding(.trailing, 16).frame(height: 46)
    }

    @ViewBuilder private var documentArea: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(model.documents) { doc in
                            HStack(spacing: 7) {
                                Button {
                                    model.selectDocument(doc.id)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: doc.table == nil ? "terminal" : "tablecells").foregroundStyle(doc.table == nil ? Palette.accent : .secondary)
                                        Text(doc.title).lineLimit(1)
                                        if doc.running { ProgressView().controlSize(.mini) }
                                    }
                                }.buttonStyle(.plain)
                                Button { model.closeDocument(doc) } label: { Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(.secondary) }
                                    .buttonStyle(.plain).disabled(doc.running).help("Close tab; SQL drafts are saved locally while open")
                            }
                            .padding(.horizontal, 10).frame(height: 28)
                            .background(model.selectedDocumentID == doc.id ? Palette.accent.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(model.selectedDocumentID == doc.id ? Palette.accent.opacity(0.5) : .clear))
                            .help(model.profile(doc.connectionID)?.name ?? doc.title)
                        }
                    }.padding(.leading, 7)
                }
                iconButton("New Query Console", "plus") { model.newConsole() }.padding(.trailing, 6)
            }.frame(height: 39)
            rule
            if let doc = model.document {
                if doc.table != nil { TableDocumentView(document: doc) }
                else { ConsoleView(document: doc) }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "terminal").font(.system(size: 30)).foregroundStyle(.tertiary)
                    Button("New Query Console") { model.newConsole() }
                    Button("Open SQL File…") { WorkspaceFiles.openSQL(in: model) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.pane()
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "cylinder.split.1x2").foregroundStyle(Palette.accent)
            Text(model.selectedConnection?.name ?? "No connection")
            if model.selectedConnection?.isDemo == true { Text("Local demo").foregroundStyle(.secondary) }
            Text("›").foregroundStyle(.tertiary)
            Text(model.document?.title ?? "").foregroundStyle(.secondary)
            Spacer()
            if let doc = model.document {
                if doc.running { Text("Running…").foregroundStyle(Palette.accent) }
                else if let elapsed = doc.elapsed { Text("\(Int(elapsed * 1000)) ms").monospacedDigit().foregroundStyle(.secondary) }
                Text("UTF-8").foregroundStyle(.secondary)
                Text("SQL").foregroundStyle(.secondary)
            }
        }.font(Typography.ui(11)).padding(.horizontal, 13).frame(height: 25)
    }
}
