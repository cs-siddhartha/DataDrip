import SwiftUI
import DataDripCore

struct ExplorerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var search = ""
    @State private var searching = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Database Explorer").fontWeight(.semibold)
                Spacer()
                iconButton("Search Objects", "magnifyingglass", active: searching) { searching.toggle(); if !searching { search = "" } }
                iconButton("Hide Explorer", "minus") { model.showExplorer = false }
            }.padding(.horizontal, 12).frame(height: 39)
            rule
            HStack(spacing: 7) {
                iconButton("Add Connection", "plus") { openWindow(id: "connections") }
                iconButton("Data Sources", "cylinder.split.1x2.fill") { openWindow(id: "connections") }
                iconButton("Refresh", "arrow.triangle.2.circlepath") {
                    if let id = model.selectedConnectionID { Task { await model.refresh(id) } }
                }
                Rectangle().fill(Palette.rule).frame(width: 1, height: 17)
                iconButton("New Query Console", "terminal") { model.newConsole() }
                Spacer()
            }.padding(.horizontal, 9).frame(height: 34)
            if searching {
                TextField("Search objects", text: $search).textFieldStyle(.roundedBorder).padding(8)
                    .onExitCommand { searching = false; search = "" }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.connections) { connection in
                        ConnectionTree(connection: connection, search: search)
                    }
                }
                .disclosureGroupStyle(CompactExplorerDisclosureStyle())
                .transaction { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
                .padding(.horizontal, 8).padding(.top, 4)
            }
            Spacer(minLength: 0)
            HStack {
                Text("\(model.connections.count) data source\(model.connections.count == 1 ? "" : "s")")
                Spacer()
            }.font(.system(size: 10)).foregroundStyle(.tertiary).padding(10)
        }.pane()
    }
}

struct ConnectionTree: View {
    @Environment(AppModel.self) private var model
    let connection: ConnectionProfile
    let search: String
    @State private var expanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if let cached = model.catalogs[connection.id]?.objects {
                let objects = cached.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.columns.contains { $0.name.localizedCaseInsensitiveContains(search) || $0.type.localizedCaseInsensitiveContains(search) } }
                if objects.isEmpty {
                    Text(cached.isEmpty ? "No tables or views" : "No matching objects")
                        .foregroundStyle(.secondary).font(.system(size: 11)).frame(minHeight: 22, alignment: .leading)
                } else {
                    ForEach(Array(Set(objects.map(\.schema))).sorted(), id: \.self) { schema in
                        SchemaTree(connectionID: connection.id, schema: schema, objects: objects.filter { $0.schema == schema })
                    }
                }
            } else if model.catalogs[connection.id]?.isLoading == true {
                Text("Loading catalog…").foregroundStyle(.secondary).font(.system(size: 11)).frame(minHeight: 22, alignment: .leading)
            } else {
                Button(model.catalogs[connection.id]?.error == nil ? "Connect and load objects" : "Retry loading objects") { Task { await model.refresh(connection.id) } }
                    .buttonStyle(.plain).foregroundStyle(.secondary).font(.system(size: 11)).frame(minHeight: 22, alignment: .leading)
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: connection.kind == .postgres ? "cylinder.split.1x2.fill" : "externaldrive").foregroundStyle(Palette.accent)
                Text(connection.name).lineLimit(1)
                Spacer(minLength: 0)
                Circle().fill(statusColor).frame(width: 5, height: 5)
            }.contentShape(Rectangle())
                .onTapGesture { model.selectConnection(connection.id); expanded.toggle() }
        }
        .padding(.horizontal, 5)
        .tint(.secondary)
        .background(model.selectedConnectionID == connection.id ? Palette.raised : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contextMenu {
            Button("New Query Console") { model.newConsole(connectionID: connection.id) }
            Button("Refresh") { Task { await model.refresh(connection.id) } }
        }
        .help("\(connection.kind.rawValue) · \(catalogStatus)")
    }
    private var catalogStatus: String {
        if model.catalogs[connection.id]?.isLoading == true { return "Loading catalog…" }
        if model.catalogs[connection.id]?.error != nil { return "Catalog refresh failed" }
        return model.catalogs[connection.id]?.objects == nil ? "Catalog not loaded" : "Catalog loaded"
    }

    private var statusColor: Color {
        if model.catalogs[connection.id]?.isLoading == true { return .gray }
        if model.catalogs[connection.id]?.error != nil { return .red }
        return model.catalogs[connection.id]?.objects == nil ? .gray : .green
    }
}

struct SchemaTree: View {
    let connectionID: UUID
    let schema: String
    let objects: [DatabaseObject]
    @State private var expanded = true
    @State private var tablesExpanded = true
    @State private var viewsExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            objectGroup("tables", objects: objects.filter { $0.kind == .table }, expanded: $tablesExpanded)
            objectGroup("views", objects: objects.filter { $0.kind == .view }, expanded: $viewsExpanded)
        } label: {
            Label(schema, systemImage: "square.grid.2x2")
        }
    }

    @ViewBuilder private func objectGroup(_ name: String, objects group: [DatabaseObject], expanded: Binding<Bool>) -> some View {
        if !group.isEmpty {
            DisclosureGroup(isExpanded: expanded) {
                ForEach(group) { object in
                    ObjectTree(object: object, connectionID: connectionID)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder").foregroundStyle(Palette.accent)
                    Text(name); Text("\(group.count)").foregroundStyle(.tertiary)
                }
            }
        }
    }
}

struct ObjectTree: View {
    @Environment(AppModel.self) private var model
    let object: DatabaseObject
    let connectionID: UUID
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            ForEach(object.columns, id: \.name) { column in
                Label("\(column.name) · \(column.type)", systemImage: "rectangle.split.1x2").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).frame(height: 22, alignment: .leading)
            }
        } label: {
            Label(object.name, systemImage: object.kind == .view ? "eye.square" : "tablecells")
                .lineLimit(1).contentShape(Rectangle())
                .onTapGesture(count: 2) { model.openTable(object, connectionID: connectionID) }
        }
        .contextMenu {
            Button("Open Data") { model.openTable(object, connectionID: connectionID) }
            Button("Copy Qualified Name") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(object.qualifiedName, forType: .string) }
        }
    }
}

/// Gives every tree level the same compact geometry without the native disclosure style's spacing and animation.
private struct CompactExplorerDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button { configuration.isExpanded.toggle() } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                        .frame(width: 12, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 22)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
            .accessibilityAction { configuration.isExpanded.toggle() }
            if configuration.isExpanded {
                VStack(alignment: .leading, spacing: 0) { configuration.content }
                    .padding(.leading, 16)
                    .transition(.identity)
            }
        }
    }
}
