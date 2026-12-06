import Foundation
import Testing
@testable import MediApp

/// Only the exact forms are read; Calendar would quietly roll a time like 24:00 over into the next day.
struct LocalDateTimeTests {
    @Test(arguments: ["8:00", "24:00", "12:60", "12:00:00", "12.00", ""])
    func malformedTimesAreRejected(_ text: String) {
        #expect(throws: DecodingError.self) { try decodeString(LocalTime.self, text) }
    }

    @Test(arguments: ["2026-02-29", "2026-13-01", "2026-12-1", "26-12-01", "2026-12-01T08:00"])
    func malformedDatesAreRejected(_ text: String) {
        #expect(throws: DecodingError.self) { try decodeString(LocalDate.self, text) }
    }
}

private func decodeString<Value: Decodable>(_ type: Value.Type, _ text: String) throws -> Value {
    try JSONDecoder().decode(type, from: JSONEncoder().encode(text))
}
