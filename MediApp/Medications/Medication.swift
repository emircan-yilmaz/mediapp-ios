import Foundation
import GRDB

/// Mirrors the backend's medications table. Deleted rows are only marked, never removed.
nonisolated struct Medication: Codable, Equatable, Identifiable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "medications"

    var id: String
    var profileId: String
    var name: String
    var strength: String?
    var form: MedicationForm
    var notes: String?
    var color: String?
    var expiryDate: LocalDate?
    var openedOn: LocalDate?
    var discardDaysAfterOpening: Int?
    var archivedAt: Date?
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
}

/// Stored with the API's names ("tablet").
nonisolated enum MedicationForm: String, Codable, CaseIterable {
    case tablet, capsule, syrup, drops, spray, inhaler, injection, cream, patch, suppository, other
}
