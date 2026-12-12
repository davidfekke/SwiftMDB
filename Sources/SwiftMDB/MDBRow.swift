import MDB

/// One row of a table, with values already copied out of the database.
///
/// Values are the display strings produced by libmdb's column binding:
///
/// - Numbers are decimal text (`"42"`, `"3.14"`).
/// - Dates use libmdb's default `%m/%d/%y %H:%M:%S` format.
/// - Booleans are `"True"`/`"False"` (libmdb's word format).
/// - A SQL `NULL` and an empty string are both represented as `""`.
///
/// Rows are independent value snapshots; they remain valid after the table is
/// deallocated or advanced.
public struct MDBRow: Sendable {
    /// The columns of the table this row came from, in table order.
    public let columns: [MDBColumn]

    private let values: [String]
    private let indexes: [String: Int]

    init(columns: [MDBColumn], values: [String]) {
        self.columns = columns
        self.values = values

        var indexes = [String: Int](minimumCapacity: columns.count)
        for (index, column) in columns.enumerated() {
            indexes[column.name.lowercased()] = index
        }
        self.indexes = indexes
    }

    /// The value for `column`, matched case-insensitively, or `nil` if the
    /// table has no such column.
    public subscript(_ column: String) -> String? {
        guard let index = indexes[column.lowercased()], values.indices.contains(index) else {
            return nil
        }
        return values[index]
    }

    /// The value at a positional column index, or `nil` if out of range.
    public subscript(index: Int) -> String? {
        values.indices.contains(index) ? values[index] : nil
    }

    /// All values keyed by column name, in table order.
    public var valuesByName: [String: String] {
        var result = [String: String](minimumCapacity: columns.count)
        for (index, column) in columns.enumerated() where values.indices.contains(index) {
            result[column.name] = values[index]
        }
        return result
    }
}
