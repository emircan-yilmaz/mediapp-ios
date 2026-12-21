import Foundation
import GRDB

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
    // updatedAt of the copy the server has; while the two differ, an edit waits to be sent.
    var serverUpdatedAt: Date?
}

// Raw values are the API's names, don't rename.
nonisolated enum MedicationForm: String, Codable, CaseIterable {
    case tablet, capsule, syrup, drops, spray, inhaler, injection, cream, patch, suppository, other
}
