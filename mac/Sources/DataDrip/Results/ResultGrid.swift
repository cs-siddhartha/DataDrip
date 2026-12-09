import SwiftUI
import AppKit
import DataDripCore

/// NSTableView reuses visible cells and supports native column resizing and keyboard row selection.
struct ResultGrid: NSViewRepresentable {
    var result: QueryResult
    var fontSize: Double
    var filter: String
    var hiddenColumns: Set<Int>

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasHorizontalScroller = true; scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let table = CopyTableView()
        table.delegate = context.coordinator; table.dataSource = context.coordinator
        table.gridStyleMask = [.solidHorizontalGridLineMask, .solidVerticalGridLineMask]
        table.gridColor = NSColor(Palette.rule)
        table.backgroundColor = NSColor(Palette.surface)
        table.usesAlternatingRowBackgroundColors = false
        table.allowsMultipleSelection = true; table.allowsColumnSelection = false
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.style = .plain; table.intercellSpacing = NSSize(width: 12, height: 0)
        table.setAccessibilityLabel("Query results, read only")
        table.headerView = NSTableHeaderView()
        scroll.documentView = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? CopyTableView else { return }
        let coordinator = context.coordinator
        let changed = coordinator.resultID != result.id || coordinator.filter != filter || coordinator.hidden != hiddenColumns || coordinator.fontSize != fontSize
        guard changed else { return }
        let newResult = coordinator.resultID != result.id
        coordinator.resultID = result.id
        coordinator.filter = filter; coordinator.hidden = hiddenColumns
        coordinator.fontSize = fontSize; coordinator.result = result
        coordinator.rows = result.rows.enumerated().filter { filter.isEmpty || $0.element.contains { ($0 ?? "NULL").localizedCaseInsensitiveContains(filter) } }.map(\.offset)
        if newResult {
            for column in table.tableColumns { table.removeTableColumn(column) }
            let number = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
            number.title = ""; number.width = 40; number.minWidth = 34
            table.addTableColumn(number)
            for (index, title) in result.columns.enumerated() {
                let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(index)))
                column.title = title; column.minWidth = 65; column.maxWidth = 1500
                let sample = result.rows.prefix(40).map { ($0[index] ?? "NULL").count }.max() ?? 0
                column.width = CGFloat(min(320, max(110, max(title.count + 3, min(sample, 38)) * 8)))
                table.addTableColumn(column)
            }
        }
        for column in table.tableColumns {
            if let index = Int(column.identifier.rawValue) { column.isHidden = hiddenColumns.contains(index) }
        }
        table.rowHeight = max(25, fontSize * Typography.lineHeight + 9)
        table.copyRows = { [weak coordinator, weak table] in
            guard let coordinator, let table else { return }
            let indices = table.selectedRowIndexes.isEmpty ? IndexSet(integersIn: 0..<coordinator.rows.count) : table.selectedRowIndexes
            let visible = result.columns.indices.filter { !hiddenColumns.contains($0) }
            let rows = indices.compactMap { row in
                coordinator.rows.indices.contains(row) ? coordinator.rows[row] : nil
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(result.tsv(rowIndices: rows, columnIndices: visible), forType: .string)
        }
        table.reloadData()
    }

    @MainActor final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var result = QueryResult(columns: [], rows: [], totalRows: 0)
        var rows: [Int] = []
        var resultID: UUID?
        var filter = ""
        var hidden: Set<Int> = []
        var fontSize = Typography.defaultCodeSize
        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, rows.indices.contains(row) else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("cell")
            let field = (tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTextField) ?? NSTextField(labelWithString: "")
            field.identifier = identifier; field.lineBreakMode = .byTruncatingTail
            field.font = Typography.nativeCode(fontSize)
            if let column = Int(tableColumn.identifier.rawValue) {
                let value = result.rows[rows[row]][column]
                field.stringValue = value ?? "NULL"
                field.textColor = value == nil ? .tertiaryLabelColor : .labelColor
                field.alignment = value.flatMap(Double.init) == nil ? .left : .right
                field.toolTip = value ?? "SQL NULL"
            } else {
                field.stringValue = String(rows[row] + 1); field.textColor = .tertiaryLabelColor; field.alignment = .right
            }
            field.setAccessibilityLabel("\(tableColumn.title), row \(row + 1): \(field.stringValue)")
            return field
        }

        func tableView(_ tableView: NSTableView, shouldEdit tableColumn: NSTableColumn?, row: Int) -> Bool { false }

    }
}

@MainActor final class CopyTableView: NSTableView {
    var copyRows: (() -> Void)?
    @objc func copy(_ sender: Any?) { copyRows?() }
    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "c" { copyRows?(); return }
        super.keyDown(with: event)
    }
}
