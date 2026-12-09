import SwiftUI
import DataDripCore

struct TableDocumentView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppPreferences.editorFontSizeKey) private var fontSize = Typography.defaultCodeSize
    @Bindable var document: QueryDocument

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                iconButton("Reload Table", "arrow.triangle.2.circlepath") { model.applyTableFilter(document) }.disabled(document.running)
                Text("Read only").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text(model.profile(document.connectionID)?.name ?? "").font(.system(size: 11)).foregroundStyle(.secondary)
            }.padding(.horizontal, 10).frame(height: 33)
            rule
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
                TextField("WHERE expression", text: $document.whereClause).onSubmit { model.applyTableFilter(document) }
                Rectangle().fill(Palette.rule).frame(width: 1)
                TextField("ORDER BY expression", text: $document.orderClause).onSubmit { model.applyTableFilter(document) }
                Button("Apply") { model.applyTableFilter(document) }.disabled(document.running)
            }.textFieldStyle(.plain).font(Typography.code(12)).padding(.horizontal, 12).frame(height: 31).background(Palette.raised)
            if let result = document.currentResult {
                ResultGrid(result: result, fontSize: fontSize, filter: "", hiddenColumns: [])
                Text("\(result.rows.count) rows fetched · Read only").font(.system(size: 11)).foregroundStyle(.secondary).padding(9)
            } else { Spacer(); Text(document.running ? "Loading…" : document.output).foregroundStyle(.secondary); Spacer() }
        }
    }
}
