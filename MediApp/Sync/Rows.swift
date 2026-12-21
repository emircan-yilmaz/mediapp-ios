import Foundation

// The API's rows (backend: Features/Sync/SyncContracts.cs); the profile comes from the URL.
nonisolated struct Changes: Decodable {
    var medications: [MedicationRow]
    var schedules: [ScheduleRow]
    var doseEvents: [DoseEventRow]
    var appointments: [AppointmentRow]
    var cursor: Int64
    var hasMore: Bool
}

// The tables' rows as they are; the server ignores fields it doesn't know, like profileId.
nonisolated struct Push: Encodable {
    var medications: [Medication]
    var schedules: [Schedule]
    var doseEvents: [DoseEvent]
    var appointments: [Appointment]

    var isEmpty: Bool { medications.isEmpty && schedules.isEmpty && doseEvents.isEmpty && appointments.isEmpty }

    // Up to 500 rows per list; each request saves medications before their schedules and doses.
    var pages: [Push] {
        let count = [medications.count, schedules.count, doseEvents.count, appointments.count].max()!
        return stride(from: 0, to: count, by: 500).map { start in
            func page<T>(_ rows: [T]) -> [T] { Array(rows.dropFirst(start).prefix(500)) }
            return Push(medications: page(medications), schedules: page(schedules), doseEvents: page(doseEvents), appointments: page(appointments))
        }
    }
}

nonisolated struct MedicationRow: Decodable {
    let id: String
    let name: String
    let form: MedicationForm
    let strength: String?
    let notes: String?
    let color: String?
    let expiryDate: LocalDate?
    let openedOn: LocalDate?
    let discardDaysAfterOpening: Int?
    let archivedAt: Date?
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?

    // The server's copy, so its serverUpdatedAt is its own updatedAt.
    func medication(profileId: String) -> Medication {
        Medication(
            id: id, profileId: profileId, name: name, strength: strength, form: form, notes: notes, color: color,
            expiryDate: expiryDate, openedOn: openedOn, discardDaysAfterOpening: discardDaysAfterOpening, archivedAt: archivedAt,
            createdAt: createdAt, updatedAt: updatedAt, deletedAt: deletedAt, serverUpdatedAt: updatedAt
        )
    }
}

nonisolated struct ScheduleRow: Decodable {
    let id: String
    let medicationId: String
    let startDate: LocalDate
    let endDate: LocalDate?
    let doseAmount: Double
    let doseUnit: String
    let instructions: String?
    let rule: ScheduleRule
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?

    var schedule: Schedule {
        Schedule(
            id: id, medicationId: medicationId, startDate: startDate, endDate: endDate, doseAmount: doseAmount, doseUnit: doseUnit,
            instructions: instructions, rule: rule, createdAt: createdAt, updatedAt: updatedAt, deletedAt: deletedAt,
            serverUpdatedAt: updatedAt
        )
    }
}

nonisolated struct DoseEventRow: Decodable {
    let id: String
    let medicationId: String
    let scheduleId: String?
    let scheduledFor: Date?
    let action: DoseAction
    let occurredAt: Date
    let previousEventId: String?
    let source: DoseEventSource
    let createdAt: Date

    func doseEvent(profileId: String) -> DoseEvent {
        DoseEvent(
            id: id, profileId: profileId, medicationId: medicationId, scheduleId: scheduleId, scheduledFor: scheduledFor,
            action: action, occurredAt: occurredAt, previousEventId: previousEventId, source: source, createdAt: createdAt,
            synced: true
        )
    }
}

nonisolated struct AppointmentRow: Decodable {
    let id: String
    let seriesId: String?
    let title: String
    let location: String?
    let notes: String?
    let startsAt: Date
    let reminders: [AppointmentReminder]
    let archivedAt: Date?
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?

    func appointment(profileId: String) -> Appointment {
        Appointment(
            id: id, profileId: profileId, seriesId: seriesId, title: title, location: location, notes: notes, startsAt: startsAt,
            reminders: reminders, archivedAt: archivedAt, createdAt: createdAt, updatedAt: updatedAt, deletedAt: deletedAt,
            serverUpdatedAt: updatedAt
        )
    }
}

nonisolated enum SyncJSON {
    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Date(milliseconds: date.milliseconds).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = parse(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 time: \(text)")
            }
            return date
        }
        return decoder
    }

    // "2026-12-20T10:00:00.1234567+00:00" or "...Z", with or without a fraction, which is cut to milliseconds.
    static func parse(_ text: String) -> Date? {
        var whole = text
        var milliseconds: Int64 = 0
        if let dot = text.firstIndex(of: ".") {
            let digits = text[text.index(after: dot)...].prefix(while: \.isNumber)
            milliseconds = Int64((digits + "000").prefix(3))!
            whole.removeSubrange(dot..<text.index(dot, offsetBy: digits.count + 1))
        }
        guard let date = try? Date(whole, strategy: .iso8601) else { return nil }
        return Date(milliseconds: date.milliseconds + milliseconds)
    }
}

nonisolated extension Date {
    // Rounded, as the tables hold text GRDB cut to milliseconds, which may read back a hair below.
    var milliseconds: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }

    // A quarter millisecond in, so GRDB, which cuts to milliseconds, writes exactly these.
    init(milliseconds: Int64) {
        self.init(timeIntervalSince1970: (Double(milliseconds) + 0.25) / 1000)
    }
}
