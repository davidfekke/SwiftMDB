import XCTest
@testable import SwiftMDB

final class SwiftMDBTests: XCTestCase {
    private var fixtureURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()          // SwiftMDBTests
            .deletingLastPathComponent()          // Tests
            .appendingPathComponent("Fixtures/DateTestDatabase.mdb")
    }

    func testOpeningMissingFileThrows() {
        XCTAssertThrowsError(try MDBDatabase(path: "/nonexistent/SwiftMDB.mdb")) { error in
            guard case MDBError.openFailed = error else {
                return XCTFail("Expected openFailed, got \(error)")
            }
        }
    }

    func testCatalogColumnsAndRows() throws {
        let url = fixtureURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("Fixture missing. Run scripts/fetch-fixtures.sh first.")
        }

        let database = try MDBDatabase(contentsOf: url)
        XCTAssertEqual(database.tableNames, ["DateTest"])

        let table = try database.table(named: "DateTest")
        XCTAssertEqual(table.name, "DateTest")
        XCTAssertEqual(table.rowCount, 6)
        XCTAssertEqual(
            table.columns.map(\.name),
            ["IDCol", "DateTimeCol", "DateCol", "TimeCol", "LongTextCol", "ShortTextCol"]
        )
        XCTAssertEqual(table.columns.map(\.type), [
            .longInteger, .dateTime, .dateTime, .dateTime, .memo, .text
        ])

        let rows = Array(table)
        XCTAssertEqual(rows.count, 6)
        XCTAssertEqual(rows[0]["IDCol"], "1")
        XCTAssertEqual(rows[0]["LongTextCol"], "Hello")
        XCTAssertEqual(rows[0]["ShortTextCol"], "Hello")
        XCTAssertEqual(rows[5]["IDCol"], "6")
        XCTAssertEqual(rows[5]["ShortTextCol"], "No new line")
        XCTAssertEqual(rows[5][5], "No new line")
        XCTAssertNil(rows[0]["missing"])
        XCTAssertNil(rows[0][99])

        // A table can be iterated more than once.
        XCTAssertEqual(Array(table).count, 6)
    }

    func testTableLookupIsCaseInsensitive() throws {
        let url = fixtureURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("Fixture missing. Run scripts/fetch-fixtures.sh first.")
        }

        let database = try MDBDatabase(contentsOf: url)
        XCTAssertNoThrow(try database.table(named: "datetest"))
        XCTAssertThrowsError(try database.table(named: "MissingTable")) { error in
            guard case MDBError.tableNotFound = error else {
                return XCTFail("Expected tableNotFound, got \(error)")
            }
        }
    }
}
