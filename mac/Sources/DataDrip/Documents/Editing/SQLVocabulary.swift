import Foundation

/// SQL strings and comments may contain keyword text and must remain single coloring tokens.
enum SQLVocabulary {
    // Highlighting is bounded so very large SQL files do not monopolize an editing event.
    static let highlightCharacterLimit = 200_000

    private enum Keyword: String, CaseIterable {
        case SELECT, FROM, WHERE, ORDER, BY, GROUP, HAVING, LIMIT, OFFSET, JOIN
        case LEFT, RIGHT, INNER, OUTER, ON, AS, AND, OR, NOT, NULL, IS, IN
        case INSERT, INTO, VALUES, UPDATE, SET, DELETE, CREATE, TABLE, VIEW, DROP
        case ALTER, WITH, RECURSIVE, UNION, ALL, DISTINCT, CASE, WHEN, THEN, ELSE
        case END, ASC, DESC, BEGIN, COMMIT, ROLLBACK, RETURNING, TRUE, FALSE
    }

    static let completions = [Keyword.SELECT, .FROM, .WHERE, .LIMIT, .DISTINCT].map(\.rawValue) + [
        "\(Keyword.ORDER.rawValue) \(Keyword.BY.rawValue)",
        "\(Keyword.GROUP.rawValue) \(Keyword.BY.rawValue)",
        "\(Keyword.LEFT.rawValue) \(Keyword.JOIN.rawValue)",
        "COUNT", "SUM"
    ]

    static let tokens: NSRegularExpression = {
        let words = Keyword.allCases.map { NSRegularExpression.escapedPattern(for: $0.rawValue) }.joined(separator: "|")
        let pattern = #"(--[^\n]*|/\*[\s\S]*?\*/)|('(?:''|[^'])*')|\b("# + words + #")\b|\b([0-9]+(?:\.[0-9]+)?)\b"#
        do { return try NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
        catch { preconditionFailure("Invalid SQL token pattern: \(error)") }
    }()
}
