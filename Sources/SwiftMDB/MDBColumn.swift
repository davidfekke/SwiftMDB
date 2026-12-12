import MDB

/// The Jet data type of a column, mirroring the `MDB_*` type constants in
/// `mdbtools.h`.
public enum MDBColumnType: Int32, Hashable, Sendable {
    case unknown = 0x00
    case boolean = 0x01
    case byte = 0x02
    case integer = 0x03
    case longInteger = 0x04
    case currency = 0x05
    case single = 0x06
    case double = 0x07
    case dateTime = 0x08
    case binary = 0x09
    case text = 0x0a
    case ole = 0x0b
    case memo = 0x0c
    case repID = 0x0f
    case numeric = 0x10
    case complex = 0x12

    /// Whether the type is represented numerically by Access.
    public var isNumeric: Bool {
        switch self {
        case .byte, .integer, .longInteger, .currency, .single, .double, .numeric, .boolean:
            return true
        default:
            return false
        }
    }

    /// Whether the type is a variable-length type.
    public var isVariableLength: Bool {
        switch self {
        case .text, .memo, .ole, .binary:
            return true
        default:
            return false
        }
    }
}

/// Metadata for one column of a table.
public struct MDBColumn: Hashable, Sendable {
    /// The column name as stored in the database.
    public let name: String

    /// The column's Jet data type.
    public let type: MDBColumnType

    /// The declared column width in bytes. Variable-length columns report the
    /// maximum width declared in the table definition.
    public let size: Int

    /// The 1-based index used by `mdb_bind_column`.
    let bindIndex: Int32

    init(_ column: UnsafeMutablePointer<MdbColumn>, index: Int) {
        var rawName = column.pointee.name
        self.name = mdbCString(&rawName)
        self.type = MDBColumnType(rawValue: column.pointee.col_type) ?? .unknown
        self.size = Int(column.pointee.col_size)
        self.bindIndex = Int32(index + 1)
    }
}
