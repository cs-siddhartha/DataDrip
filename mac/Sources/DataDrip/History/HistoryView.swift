import SwiftUI
import DataDripCore

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selection: UUID?
    private var entries: [HistoryEntry] { model.history.filter { search.isEmpty || $0.sql.localizedCaseInsensitiveContains(search) } }
    private var selected: HistoryEntry? { model.history.first { $0.id == selection } }

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                VStack {
                    TextField("Search history", text: $search).textFieldStyle(.roundedBorder).padding(10)
                    List(entries, selection: $selection) { entry in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.sql.replacingOccurrences(of: "\n", with: " ")).lineLimit(2).font(Typography.code(11))
                            HStack {
                                Circle().fill(entry.succeeded ? .green : .red).frame(width: 5, height: 5)
                                Text(model.profile(entry.connectionID)?.name ?? "Connection")
                                Spacer(); Text(entry.date, style: .time)
                            }.font(.system(size: 10)).foregroundStyle(.secondary)
                        }.padding(.vertical, 4).tag(entry.id)
                    }.listStyle(.sidebar)
                }.frame(minWidth: 240, idealWidth: 280, maxWidth: 360)
                ScrollView {
                    Text(selected?.sql ?? "Select a query to preview its SQL.")
                        .font(Typography.code(13)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading).padding(20)
                }.frame(minWidth: 380)
            }
            Divider()
            HStack {
                Text("\(entries.count) queries · Stored locally").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Open in New Console") {
                    guard let selected else { return }
                    model.openHistory(selected)
                    dismiss()
                }.disabled(selected == nil).keyboardShortcut(.defaultAction)
            }.padding(14)
        }.background(Palette.surface).frame(minWidth: 760, minHeight: 480)
        .onAppear { if selection == nil { selection = entries.first?.id } }
    }
}
