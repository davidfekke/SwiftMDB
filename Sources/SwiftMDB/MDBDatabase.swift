import Foundation
import MDB

/// Errors thrown by SwiftMDB.
public enum MDBError: Error, LocalizedError, Sendable {
    /// The database file could not be opened (missing, unreadable, or not an Access file).
    case openFailed(path: String)

    /// The catalog of tables could not be read from an opened database.
    case catalogUnavailable

    /// No table with the requested name exists in the database.
    case tableNotFound(String)

    /// The table definition could not be read (for example, a corrupt table page).
    case tableUnreadable(String)

    /// A column could not be bound to its read buffer.
    case columnBindingFailed(table: String, column: String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let path):
            return "Could not open Access database at \(path)."
        case .catalogUnavailable:
            return "Could not read the table catalog from the Access database."
        case .tableNotFound(let name):
            return "Table '\(name)' was not found in the Access database."
        case .tableUnreadable(let name):
            return "Could not read the definition for table '\(name)'."
        case .columnBindingFailed(let table, let column):
            return "Could not bind column '\(column)' of table '\(table)' for reading."
        }
    }
}

/// A table discovered in the database catalog.
public struct MDBTableInfo: Hashable, Sendable {
    /// The table name as stored in the database.
    public let name: String

    /// The page number of the table definition.
    public let page: UInt32

    init(name: String, page: UInt32) {
        self.name = name
        self.page = page
    }
}

/// An open Microsoft Access database (`.mdb`, Jet 3/Jet 4).
///
/// A database is read-only and holds an open `MdbHandle`. Instances are not
/// thread-safe; use one database per thread, and do not share tables between
/// threads. Tables returned by ``table(named:)`` keep the database alive for
/// as long as they are referenced.
public final class MDBDatabase {
    /// The file URL of the open database.
    public let url: URL

    /// The user tables exposed by the database catalog, in catalog order.
    public private(set) var tables: [MDBTableInfo] = []

    private let handle: UnsafeMutablePointer<MdbHandle>
    private var catalogEntries: [UnsafeMutablePointer<MdbCatalogEntry>] = []

    /// Opens the Access database at `url`.
    ///
    /// - Throws: ``MDBError/openFailed(path:)`` if the file cannot be opened,
    ///   or ``MDBError/catalogUnavailable`` if its catalog cannot be read.
    public init(contentsOf url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw MDBError.openFailed(path: url.path)
        }
        guard let handle = mdb_open(url.path, MDB_NOFLAGS) else {
            throw MDBError.openFailed(path: url.path)
        }
        self.url = url
        self.handle = handle
        try loadCatalog()
    }

    /// Opens the Access database at `path`.
    public convenience init(path: String) throws {
        try self.init(contentsOf: URL(fileURLWithPath: path))
    }

    deinit {
        mdb_close(handle)
    }

    /// The names of the user tables in catalog order.
    public var tableNames: [String] {
        tables.map(\.name)
    }

    /// Opens a table by name (case-insensitive).
    ///
    /// The returned table owns a fresh table definition and read buffers. It
    /// keeps the database alive; release both when you are done.
    ///
    /// - Throws: ``MDBError/tableNotFound(_:)`` or
    ///   ``MDBError/tableUnreadable(_:)``.
    public func table(named name: String) throws -> MDBTable {
        guard let index = tables.firstIndex(where: {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) else {
            throw MDBError.tableNotFound(name)
        }
        return try MDBTable(database: self, entry: catalogEntries[index])
    }

    private func loadCatalog() throws {
        guard let catalog = mdb_read_catalog(handle, Int32(MDB_TABLE)) else {
            throw MDBError.catalogUnavailable
        }
        guard let entries = catalog.pointee.pdata else {
            throw MDBError.catalogUnavailable
        }

        for index in 0..<Int(catalog.pointee.len) {
            guard let rawEntry = entries[index] else { continue }
            let entry = rawEntry.assumingMemoryBound(to: MdbCatalogEntry.self)
            guard mdb_is_user_table(entry) != 0 else { continue }

            var rawName = entry.pointee.object_name
            let name = mdbCString(&rawName)
            guard !name.isEmpty else { continue }

            catalogEntries.append(entry)
            tables.append(
                MDBTableInfo(
                    name: name,
                    page: UInt32(truncatingIfNeeded: entry.pointee.table_pg)
                )
            )
        }
    }
}

/// Copies a fixed-size C character array (imported as a Swift tuple) into a
/// Swift string, stopping at the first NUL byte.
@inline(__always)
func mdbCString<T>(_ value: inout T) -> String {
    withUnsafeBytes(of: &value) { buffer in
        let end = buffer.firstIndex(of: 0) ?? buffer.endIndex
        return String(decoding: buffer[..<end], as: UTF8.self)
    }
}
