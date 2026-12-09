import SwiftUI
import DataDripCore

struct OutputView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppPreferences.editorFontSizeKey) private var fontSize = Typography.defaultCodeSize
    @State private var filter = ""
    @State private var finding = false
    @State private var columnsOpen = false
    @State private var sqlOpen = false
    @State private var hiddenColumns: Set<Int> = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Database Output").fontWeight(.semibold)
                Button { model.document?.showMessages() } label: { Label("Output", systemImage: "terminal").foregroundStyle(model.document?.isShowingMessages == true ? .primary : .secondary) }.buttonStyle(.plain)
                if let doc = model.document {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(doc.results) { result in
                                if !result.columns.isEmpty {
                                    Button {
                                        doc.selectResult(id: result.id)
                                    } label: {
                                        Label(resultName(result, doc: doc), systemImage: "tablecells")
                                            .padding(.horizontal, 9).padding(.vertical, 5)
                                            .background(!doc.isShowingMessages && doc.currentResult?.id == result.id ? Palette.raised : .clear, in: RoundedRectangle(cornerRadius: 5))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    if doc.running { ProgressView().controlSize(.mini) }
                    Text(doc.title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    if let elapsed = doc.elapsed { Text("\(Int(elapsed * 1000)) ms").font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary) }
                } else { Spacer() }
                iconButton(model.outputMaximized ? "Restore Output" : "Maximize Output", model.outputMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { model.maximizeOutput() }
                iconButton("Hide Output", "minus") { model.hideOutput() }
            }.padding(.horizontal, 12).frame(height: 38)
            rule
            if let doc = model.document {
                if doc.isShowingMessages {
                    ScrollView {
                        Text(doc.output).font(Typography.code(fontSize))
                            .foregroundStyle(doc.error == nil ? Color.secondary : Color.red).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .topLeading).padding(16)
                    }
                } else if let result = doc.currentResult, !result.columns.isEmpty {
                    resultToolbar(result)
                    rule
                    if doc.running || doc.error != nil {
                        Text(doc.running ? "Running. Showing previous results." : "Previous results. Latest execution failed.")
                            .font(.system(size: 11)).foregroundStyle(.orange).padding(5).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ResultGrid(result: result, fontSize: fontSize, filter: filter, hiddenColumns: hiddenColumns)
                    HStack(spacing: 6) {
                        if !filter.isEmpty { Text("Filtered fetched rows").foregroundStyle(.secondary) }
                        Spacer()
                        Text(result.isTruncated ? "\(result.rows.count) of \(result.totalRows) rows fetched" : "\(result.rows.count) rows")
                        Menu {
                            ForEach([100, 500, 1000, 5000], id: \.self) { limit in
                                Button("\(limit) rows on next run") { model.rowLimit = limit }
                            }
                        } label: { Image(systemName: "chevron.down") }.menuStyle(.borderlessButton).fixedSize()
                        Spacer()
                        Text("Read only").foregroundStyle(.tertiary)
                    }.font(.system(size: 11)).padding(.horizontal, 12).frame(height: 32)
                } else {
                    Spacer(); Text("Run a query to view results.").foregroundStyle(.secondary); Spacer()
                }
            } else { Spacer(); Text("No active console").foregroundStyle(.secondary); Spacer() }
        }.pane()
        .onChange(of: model.document?.currentResult?.id) { filter = ""; hiddenColumns = [] }
    }

    private func resultName(_ result: QueryResult, doc: QueryDocument) -> String {
        if let table = doc.table { return table.displayName }
        let index = (doc.results.firstIndex { $0.id == result.id } ?? 0) + 1
        return "Result \(index)"
    }

    private func resultToolbar(_ result: QueryResult) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "tablecells").foregroundStyle(Palette.accent).padding(.horizontal, 5)
            iconButton("Rerun Executed Query", "arrow.triangle.2.circlepath") {
                let document = model.document
                Task { await model.run(document, request: .rerun) }
            }.disabled(model.document?.running == true)
            iconButton("Copy All Fetched Rows with Headers", "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(result.tsv(), forType: .string)
            }
            Rectangle().fill(Palette.rule).frame(width: 1, height: 17)
            iconButton("Find in Fetched Rows", "magnifyingglass", active: finding) { finding.toggle(); if !finding { filter = "" } }
            if finding { TextField("Fetched rows only", text: $filter).textFieldStyle(.roundedBorder).frame(maxWidth: 200).onExitCommand { finding = false; filter = "" } }
            iconButton("Manage Columns", "rectangle.split.3x1", active: columnsOpen) { columnsOpen.toggle() }
                .popover(isPresented: $columnsOpen, arrowEdge: .bottom) { ColumnPicker(columns: result.columns, hidden: $hiddenColumns) }
            Button("SQL") { sqlOpen.toggle() }.buttonStyle(.plain).font(.system(size: 11)).help("View executed SQL")
                .popover(isPresented: $sqlOpen) {
                    ScrollView { Text(model.document?.executedSQL ?? "").font(Typography.code(12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14) }.frame(width: 480, height: 220)
                }
            Spacer()
            Text("CSV").font(.system(size: 11)).foregroundStyle(.secondary)
            iconButton("Export Fetched Rows to CSV", "square.and.arrow.down") { WorkspaceFiles.exportCSV(from: model) }
        }.padding(.horizontal, 9).frame(height: 32)
    }
}

struct ColumnPicker: View {
    let columns: [String]
    @Binding var hidden: Set<Int>
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Manage Columns").fontWeight(.semibold)
            TextField("Search columns", text: $search).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(columns.indices.filter { search.isEmpty || columns[$0].localizedCaseInsensitiveContains(search) }, id: \.self) { index in
                        Toggle(columns[index], isOn: Binding(get: { !hidden.contains(index) }, set: { if $0 { hidden.remove(index) } else { hidden.insert(index) } }))
                            .toggleStyle(.checkbox).font(Typography.code(12))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text("\(columns.count - hidden.count) of \(columns.count) visible").foregroundStyle(.secondary)
                Spacer(); Button("Show All") { hidden = [] }
            }.font(.system(size: 11))
        }.padding(16).frame(width: 300, height: 270)
    }
}
