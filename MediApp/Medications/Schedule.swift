import Foundation
import GRDB

/// Mirrors the backend's schedules table. The rule is stored as JSON in the same form as in fixtures/.
nonisolated struct Schedule: Codable, Equatable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "schedules"

    var id: String
    var medicationId: String
    var startDate: LocalDate
    var endDate: LocalDate?
    var doseAmount: Double
    var doseUnit: String
    var instructions: String?
    var rule: ScheduleRule
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
}
