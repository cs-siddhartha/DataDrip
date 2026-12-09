import SwiftUI
import AppKit
import CoreText
import os

enum AppPreferences {
    static let editorFontSizeKey = "editorFontSize"
    static let appearanceKey = "appearance"
}

enum AppAppearance: String, CaseIterable {
    case system, dark, light

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .dark: .dark
        case .light: .light
        }
    }
}

/// The packaged app and SwiftPM executable share typography, with native fallback when assets are absent.
enum Typography {
    static let defaultCodeSize = 13.0
    static let codeSizeRange = 10.0...24.0
    static let lineHeight = 1.2
    private static let uiFamily = "Inter-Regular"
    private static let codeFamily = "JetBrainsMono-Regular"

    static func ui(_ size: Double = 13) -> Font { .custom(uiFamily, size: size) }
    static func code(_ size: Double = defaultCodeSize) -> Font { .custom(codeFamily, size: size) }
    static func nativeCode(_ size: Double) -> NSFont {
        NSFont(name: codeFamily, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// Direct SwiftPM runs have no packaged font resources, so missing assets use the native fallback.
    static func registerBundledFonts(in bundle: Bundle = .main) {
        guard let resources = bundle.resourceURL, FileManager.default.fileExists(atPath: resources.path) else { return }
        let logger = Logger(subsystem: "com.datadrip.mac", category: "Typography")
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)
            for url in urls where ["ttf", "otf"].contains(url.pathExtension.lowercased()) {
                var error: Unmanaged<CFError>?
                if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error), let error {
                    logger.warning("Could not register bundled font: \(error.takeRetainedValue().localizedDescription, privacy: .public)")
                }
            }
        } catch {
            logger.warning("Could not read bundled fonts: \(error.localizedDescription, privacy: .public)")
        }
    }
}

private struct AppAppearanceModifier: ViewModifier {
    @AppStorage(AppPreferences.appearanceKey) private var appearance = AppAppearance.system

    func body(content: Content) -> some View {
        content.font(Typography.ui()).preferredColorScheme(appearance.colorScheme)
    }
}

extension View {
    func appAppearance() -> some View { modifier(AppAppearanceModifier()) }
}
