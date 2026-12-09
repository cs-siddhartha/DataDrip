import SwiftUI
import DataDripCore

struct ConnectionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ConnectionProfile()
    @State private var password = ""
    @State private var remember = false
    @State private var status = ""
    @State private var testing = false
    @State private var selectedTab = "General"

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Data Sources").fontWeight(.semibold)
                        Spacer()
                        Button { draft = ConnectionProfile(); password = ""; status = "" } label: { Image(systemName: "plus") }.help("New connection").disabled(testing)
                    }.padding(.top, 5)
                    Divider()
                    ForEach(model.connections) { profile in
                        Button { select(profile) } label: {
                            Label(profile.name, systemImage: "cylinder.split.1x2").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                                .background(draft.id == profile.id ? Palette.accent.opacity(0.17) : .clear, in: RoundedRectangle(cornerRadius: 5))
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                }.padding(14).frame(minWidth: 200, idealWidth: 230, maxWidth: 290)
                VStack(alignment: .leading, spacing: 18) {
                    HStack { Text("Name:").frame(width: 90, alignment: .trailing); TextField("Connection name", text: $draft.name) }
                    Picker("Settings", selection: $selectedTab) { Text("General").tag("General"); Text("TLS").tag("TLS") }.pickerStyle(.segmented).labelsHidden()
                    if draft.isDemo {
                        Label("App-owned demo database", systemImage: "externaldrive").foregroundStyle(.secondary)
                        Text(draft.database).font(.system(size: 11)).textSelection(.enabled)
                        Text("Choose + to add your own connection.").foregroundStyle(.secondary)
                    } else if selectedTab == "TLS" {
                        Picker("TLS mode", selection: $draft.sslMode) {
                            Text("Prefer TLS").tag("prefer")
                            Text("Require TLS").tag("require")
                            Text("Verify CA").tag("verify-ca")
                            Text("Verify host and CA").tag("verify-full")
                            Text("Disable TLS").tag("disable")
                        }.disabled(draft.kind == .sqlite)
                        Text("Verify modes use libpq’s root certificate configuration, including ~/.postgresql/root.crt.").font(.system(size: 11)).foregroundStyle(.secondary)
                    } else {
                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 16) {
                            GridRow {
                                Text("Database type:").frame(width: 110, alignment: .trailing)
                                Picker("Database type", selection: $draft.kind) { ForEach(DatabaseKind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden()
                            }
                            if draft.kind == .postgres {
                                GridRow { Text("Host:").frame(maxWidth: .infinity, alignment: .trailing); TextField("localhost", text: $draft.host) }
                                GridRow { Text("Port:").frame(maxWidth: .infinity, alignment: .trailing); TextField("5432", text: $draft.port) }
                                GridRow { Text("User:").frame(maxWidth: .infinity, alignment: .trailing); TextField("Username", text: $draft.username) }
                                GridRow { Text("Password:").frame(maxWidth: .infinity, alignment: .trailing); SecureField("Password", text: $password) }
                                GridRow { Color.clear.frame(width: 1, height: 1); Toggle("Save password in Keychain", isOn: $remember).toggleStyle(.checkbox) }
                            }
                            GridRow {
                                Text(draft.kind == .sqlite ? "File path:" : "Database:").frame(maxWidth: .infinity, alignment: .trailing)
                                HStack {
                                    TextField(draft.kind == .sqlite ? "/path/to/database.sqlite" : "postgres", text: $draft.database)
                                    if draft.kind == .sqlite { Button("Choose…") { chooseSQLite() } }
                                }
                            }
                        }
                    }
                    Spacer()
                    HStack(spacing: 10) {
                        Button("Test Connection") { test() }.disabled(testing || draft.isDemo)
                        if testing { ProgressView().controlSize(.small) }
                        Text(status).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }.padding(24).frame(minWidth: 450, maxWidth: .infinity).disabled(testing)
            }
            Divider()
            HStack {
                Text("Saving does not connect or run SQL.").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(close: false) }.disabled(testing || draft.isDemo)
                Button("Done") { if draft.isDemo { dismiss() } else { save(close: true) } }.keyboardShortcut(.defaultAction).disabled(testing)
            }.padding(16)
        }
        .frame(minWidth: 850, minHeight: 570).background(Palette.surface)
        .font(Typography.ui(13))
    }

    private func select(_ profile: ConnectionProfile) {
        guard !testing else { return }
        draft = profile; status = ""; remember = false; password = ""
        if profile.kind == .postgres {
            do { password = try model.savedPassword(for: profile.id); remember = !password.isEmpty }
            catch { status = error.localizedDescription }
        }
    }

    private func chooseSQLite() {
        let panel = NSOpenPanel(); panel.canChooseFiles = true; panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { draft.database = url.path; if draft.name == ConnectionProfile().name { draft.name = url.deletingPathExtension().lastPathComponent } }
    }

    private func save(close: Bool) {
        do {
            try model.saveConnection(draft, password: password, remember: remember)
            status = "Saved. Select the source in Explorer to connect."
            if close { dismiss() }
        } catch { status = error.localizedDescription }
    }

    private func test() {
        testing = true; status = "Connecting…"
        let profile = draft, secret = password
        Task {
            do { try await model.testConnection(profile, password: secret); status = "Connection successful" }
            catch { status = error.localizedDescription }
            testing = false
        }
    }
}
