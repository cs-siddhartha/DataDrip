import Foundation

struct HistoryEntry: Identifiable, Codable {
    var id = UUID()
    let connectionID: UUID
    let sql: String
    let date: Date
    let elapsed: Double
    let succeeded: Bool
}
