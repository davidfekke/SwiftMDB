import MDB

/// A read-only table backed by an `MdbTableDef`.
///
/// Iterate a table with a `for` loop:
///
/// ```swift
/// let database = try MDBDatabase(contentsOf: url)
/// let table = try database.table(named: "Customers")
///
/// for row in table {
///     print(row["CompanyName"] ?? "")
/// }
/// ```
///
/// Each call to `makeIterator()` rewinds the table, so a table can be iterated
/// more than once. A table is not thread-safe and must not be iterated by two
/// loops at the same time. The table keeps its database open; both are released
/// when the last reference goes away.
public final class MDBTable: Sequence {
    /// The table name as stored in the database.
    public let name: String

    /// The table's columns, in table order.
    public let columns: [MDBColumn]

    /// The row count declared by the table definition. This may include rows
    /// that libmdb skips (for example, deleted rows).
    public let rowCount: Int

    let database: MDBDatabase
    fileprivate let handle: UnsafeMutablePointer<MdbTableDef>
    private let buffers: [UnsafeMutableRawPointer]

    init(database: MDBDatabase, entry: UnsafeMutablePointer<MdbCatalogEntry>) throws {
        var rawEntryName = entry.pointee.object_name
        let entryName = mdbCString(&rawEntryName)

        guard let table = mdb_read_table(entry) else {
            throw MDBError.tableUnreadable(entryName)
        }

        var rawTableName = table.pointee.name
        let tableName = mdbCString(&rawTableName)

        guard let columnArray = mdb_read_columns(table),
              let columnData = columnArray.pointee.pdata
        else {
            mdb_free_tabledef(table)
            throw MDBError.tableUnreadable(tableName)
        }

        let columnCount = Int(columnArray.pointee.len)
        var columns: [MDBColumn] = []
        columns.reserveCapacity(columnCount)

        let bufferSize = Int(MDB_BIND_SIZE)
        var buffers: [UnsafeMutableRawPointer] = []
        buffers.reserveCapacity(columnCount)

        for index in 0..<columnCount {
            guard let rawColumn = columnData[index] else { continue }
            let columnPointer = rawColumn.assumingMemoryBound(to: MdbColumn.self)
            let column = MDBColumn(columnPointer, index: columns.count)

            let buffer = UnsafeMutableRawPointer.allocate(
                byteCount: bufferSize,
                alignment: 16
            )
            buffer.initializeMemory(as: UInt8.self, repeating: 0, count: bufferSize)

            guard mdb_bind_column(table, column.bindIndex, buffer, nil) > 0 else {
                buffer.deallocate()
                buffers.forEach { $0.deallocate() }
                mdb_free_tabledef(table)
                throw MDBError.columnBindingFailed(table: tableName, column: column.name)
            }

            columns.append(column)
            buffers.append(buffer)
        }

        self.name = tableName
        self.columns = columns
        self.rowCount = Int(table.pointee.num_rows)
        self.database = database
        self.handle = table
        self.buffers = buffers
    }

    deinit {
        mdb_free_tabledef(handle)
        for buffer in buffers {
            buffer.deallocate()
        }
    }

    /// Rewinds the table and returns a new row iterator.
    public func makeIterator() -> MDBRowIterator {
        mdb_rewind_table(handle)
        return MDBRowIterator(table: self)
    }

    /// Copies the currently fetched row out of the C buffers.
    func makeRow() -> MDBRow {
        let values = buffers.map { buffer in
            String(cString: buffer.assumingMemoryBound(to: CChar.self))
        }
        return MDBRow(columns: columns, values: values)
    }
}

/// Iterates the live rows of a table.
///
/// Iteration stops at the first row fetch that libmdb reports as exhausted, as
/// required: repeated calls after the end of a table would re-read its last
/// page.
public final class MDBRowIterator: IteratorProtocol {
    private let table: MDBTable
    private var finished = false

    init(table: MDBTable) {
        self.table = table
    }

    public func next() -> MDBRow? {
        guard !finished else { return nil }
        guard mdb_fetch_row(table.handle) != 0 else {
            finished = true
            return nil
        }
        return table.makeRow()
    }
}
