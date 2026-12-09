import SwiftUI

struct AppSettingsView: View {
    @AppStorage(AppPreferences.editorFontSizeKey) private var fontSize = Typography.defaultCodeSize
    @AppStorage(AppPreferences.appearanceKey) private var appearance = AppAppearance.system

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                Text("System").tag(AppAppearance.system)
                Text("Dark").tag(AppAppearance.dark)
                Text("Light").tag(AppAppearance.light)
            }
            Stepper("SQL and grid font size: \(Int(fontSize))", value: $fontSize, in: Typography.codeSizeRange)
            Text("Connection passwords are saved in Keychain only when selected. SQL drafts and the last \(WorkspacePolicy.historyLimit) queries are stored locally in Application Support/DataDrip.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }.padding(24).frame(width: 460)
    }
}
