import SwiftUI
import DataDripCore

enum Palette {
    static let chrome = adaptive(0x27282D, 0xE9EBEF)
    static let surface = adaptive(0x191A1C, 0xFFFFFF)
    static let raised = adaptive(0x25272A, 0xF2F3F6)
    static let rule = adaptive(0x35373D, 0xDFE2E8)
    static let accent = Color(red: 0.47, green: 0.61, blue: 1)
    static let keyword = adaptive(0xCF997E, 0x8843AD)
    static let string = adaptive(0x91B884, 0x407C39)
    static let number = adaptive(0x83B8C9, 0x286D9C)
    private static func adaptive(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

extension TransactionState {
    var displayName: String {
        switch self {
        case .idle: "Auto"
        case .active: "In transaction"
        case .failed: "Failed transaction"
        case .disconnected: "Disconnected"
        }
    }
}

var rule: some View { Rectangle().fill(Palette.rule).frame(height: 1) }

@MainActor func iconButton(_ title: String, _ symbol: String, active: Bool = false, color: Color = .secondary, action: @escaping () -> Void) -> some View {
    Button(action: action) { Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(active ? Palette.accent : color).frame(width: 27, height: 26).background(active ? Palette.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 5)) }
        .buttonStyle(.plain).help(title).accessibilityLabel(title)
}

extension View {
    func pane() -> some View { background(Palette.surface).clipShape(RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).stroke(Palette.rule.opacity(0.35))) }
}
