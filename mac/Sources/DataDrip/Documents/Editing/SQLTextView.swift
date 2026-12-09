import SwiftUI
import AppKit

/// AppKit preserves native undo, selection, find, and keyboard behavior while adding SQL coloring and a gutter.
struct SQLTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var selection: NSRange
    var fontSize: Double
    var completions: [String]
    var onRun: (QueryRunRequest) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true; scroll.drawsBackground = false
        let view = QueryTextView()
        view.isRichText = false; view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false; view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false; view.isContinuousSpellCheckingEnabled = false
        view.allowsUndo = true; view.usesFindBar = true
        view.isVerticallyResizable = true; view.isHorizontallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.containerSize = NSSize(width: 100000, height: 10000000)
        view.textContainer?.widthTracksTextView = false
        view.minSize = NSSize(width: 0, height: 0); view.maxSize = NSSize(width: 100000, height: 10000000)
        view.textContainerInset = NSSize(width: 12, height: 14)
        view.backgroundColor = NSColor(Palette.surface)
        view.insertionPointColor = .labelColor
        view.setAccessibilityLabel("SQL editor")
        view.delegate = context.coordinator
        view.string = text
        view.runQuery = onRun
        scroll.documentView = view
        let ruler = LineNumberRuler(textView: view)
        scroll.verticalRulerView = ruler; scroll.hasVerticalRuler = true; scroll.rulersVisible = true
        context.coordinator.editor = view
        context.coordinator.style()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? QueryTextView else { return }
        view.runQuery = onRun
        if view.string != text {
            view.string = text
            view.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
            context.coordinator.style()
        }
        if view.font?.pointSize != CGFloat(fontSize) { context.coordinator.style() }
        scroll.verticalRulerView?.needsDisplay = true
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SQLTextView
        weak var editor: QueryTextView?
        init(_ parent: SQLTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let editor else { return }
            parent.text = editor.string
            style()
            editor.enclosingScrollView?.verticalRulerView?.needsDisplay = true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let editor else { return }
            parent.selection = editor.selectedRange()
        }

        func style() {
            guard let editor, let storage = editor.textStorage else { return }
            let range = NSRange(location: 0, length: storage.length)
            let font = Typography.nativeCode(parent.fontSize)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = Typography.lineHeight
            paragraph.tabStops = []; paragraph.defaultTabInterval = font.pointSize * 2.4
            storage.beginEditing()
            storage.setAttributes([.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph], range: range)
            let bounded = NSRange(location: 0, length: min(range.length, SQLVocabulary.highlightCharacterLimit))
            for match in SQLVocabulary.tokens.matches(in: editor.string, range: bounded) {
                let color: NSColor
                if match.range(at: 1).location != NSNotFound { color = NSColor.secondaryLabelColor }
                else if match.range(at: 2).location != NSNotFound { color = NSColor(Palette.string) }
                else if match.range(at: 3).location != NSNotFound { color = NSColor(Palette.keyword) }
                else { color = NSColor(Palette.number) }
                storage.addAttribute(.foregroundColor, value: color, range: match.range)
            }
            storage.endEditing()
            editor.typingAttributes = [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
            editor.font = font
        }

        func textView(_ textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
            let prefix = (textView.string as NSString).substring(with: charRange)
            return Array(Set(parent.completions + SQLVocabulary.completions)).filter { $0.lowercased().hasPrefix(prefix.lowercased()) }.sorted()
        }
    }
}

/// Run is a local editor command; Option-Escape keeps AppKit's completion interaction.
@MainActor final class QueryTextView: NSTextView {
    var runQuery: ((QueryRunRequest) -> Void)?
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 && event.modifierFlags.contains(.command) {
            runQuery?(event.modifierFlags.contains(.shift) ? .script : .currentStatement)
            return
        }
        super.keyDown(with: event)
    }
}

@MainActor final class LineNumberRuler: NSRulerView {
    weak var textView: NSTextView?
    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView; ruleThickness = 48
    }
    required init(coder: NSCoder) { fatalError("LineNumberRuler is created programmatically") }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        NSColor(Palette.surface).setFill(); rect.fill()
        guard let view = textView, let layout = view.layoutManager, let container = view.textContainer else { return }
        let visible = view.visibleRect
        let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let string = view.string as NSString
        let charStart = glyphs.location < layout.numberOfGlyphs ? layout.characterIndexForGlyph(at: glyphs.location) : 0
        var line = string.substring(to: min(charStart, string.length)).filter { $0 == "\n" }.count + 1
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor.tertiaryLabelColor]
        layout.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
            let label = String(line) as NSString
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: self.ruleThickness - size.width - 10, y: used.minY + view.textContainerOrigin.y - visible.minY + 1), withAttributes: attributes)
            line += 1
        }
        if string.length == 0 { ("1" as NSString).draw(at: NSPoint(x: 29, y: 15), withAttributes: attributes) }
    }
}
