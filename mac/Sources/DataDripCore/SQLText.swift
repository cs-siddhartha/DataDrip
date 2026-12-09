import Foundation

/// Statement boundaries respect SQL strings, quoted identifiers, nested comments, and PostgreSQL dollar quotes.
public enum SQLText {
    public static func quoteIdentifier(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

    /// Return UTF-16 ranges compatible with NSTextView selections, excluding trailing whitespace-only fragments.
    public static func statementRanges(_ sql: String) -> [NSRange] {
        let chars = Array(sql.utf16)
        var ranges: [NSRange] = []
        var start = 0, i = 0, blockDepth = 0
        var quote: UInt16? = nil
        var escapeString = false
        var lineComment = false
        var dollar: [UInt16] = []
        while i < chars.count {
            let c = chars[i], next: UInt16 = i + 1 < chars.count ? chars[i + 1] : 0
            if lineComment { if c == 10 { lineComment = false }; i += 1; continue }
            if blockDepth > 0 {
                if c == 47 && next == 42 { blockDepth += 1; i += 2 }
                else if c == 42 && next == 47 { blockDepth -= 1; i += 2 }
                else { i += 1 }; continue
            }
            if !dollar.isEmpty {
                if i + dollar.count <= chars.count && Array(chars[i..<(i + dollar.count)]) == dollar { i += dollar.count; dollar = [] }
                else { i += 1 }; continue
            }
            if let q = quote {
                if c == q { if next == q { i += 2; continue }; quote = nil }
                // PostgreSQL E-strings permit escaped quotes; ordinary strings do not.
                if c == 92 && q == 39 && escapeString { i += min(2, chars.count - i); continue }
                i += 1; continue
            }
            if c == 45 && next == 45 { lineComment = true; i += 2; continue }
            if c == 47 && next == 42 { blockDepth = 1; i += 2; continue }
            if c == 39 || c == 34 || c == 96 || c == 91 {
                quote = c == 91 ? 93 : c
                escapeString = c == 39 && i > 0 && (chars[i - 1] == 69 || chars[i - 1] == 101) && (i < 2 || !isIdentifier(chars[i - 2]))
                i += 1; continue
            }
            if c == 36 && (i == 0 || !isIdentifier(chars[i - 1])) {
                var end = i + 1
                while end < chars.count && (isIdentifier(chars[end]) && chars[end] != 36) { end += 1 }
                if end < chars.count && chars[end] == 36 {
                    dollar = Array(chars[i...end]); i = end + 1; continue
                }
            }
            if c == 59 { ranges.append(NSRange(location: start, length: i + 1 - start)); start = i + 1 }
            i += 1
        }
        if start < chars.count { ranges.append(NSRange(location: start, length: chars.count - start)) }
        return ranges.filter { !(sql as NSString).substring(with: $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private static func isIdentifier(_ c: UInt16) -> Bool { (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c) || c == 95 || c == 36 }

    /// An explicit selection takes precedence; otherwise find the statement containing the caret.
    public static func currentStatement(in sql: String, selection: NSRange) -> String {
        let text = sql as NSString
        if selection.length > 0 && NSMaxRange(selection) <= text.length { return text.substring(with: selection) }
        let ranges = statementRanges(sql)
        guard let range = ranges.first(where: { selection.location < NSMaxRange($0) }) ?? ranges.last else { return "" }
        return text.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
