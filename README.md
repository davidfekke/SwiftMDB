# SwiftMDB

A Swift wrapper around [`libmdb`](https://github.com/mdbtools/mdbtools), the core
library of **MDB Tools**, for reading Microsoft Access databases (`.mdb`,
Jet 3 and Jet 4) on macOS.

The C library ships inside the package as `Frameworks/MDB.xcframework`, so
consumers do not need Homebrew, `pkg-config`, or a separate mdbtools install.

## Requirements

- macOS 13 or later
- Apple silicon (`arm64`) or Intel (`x86_64`)

The bundled XCFramework contains a universal `macos-arm64_x86_64` slice built
with a macOS 13 deployment target. See
[Rebuilding the XCFramework](#rebuilding-the-xcframework) to rebuild it.

## Installation

Add the package to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/davidfekke/SwiftMDB.git", from: "1.0.0")
]
```

and depend on the `SwiftMDB` product:

```swift
.target(
    name: "YourTarget",
    dependencies: ["SwiftMDB"]
)
```

## Usage

```swift
import SwiftMDB

let database = try MDBDatabase(contentsOf: databaseURL)

print(database.tableNames)          // ["Customers", "Orders", ...]

let customers = try database.table(named: "Customers")
print(customers.columns.map(\.name))
print(customers.columns.map(\.type)) // [.longInteger, .text, ...]

for row in customers {
    print(row["CompanyName"] ?? "")
    print(row["CustomerID"] ?? "")
}
```

A table can be iterated more than once; each iteration rewinds the table.

## API

| Type | Purpose |
| --- | --- |
| `MDBDatabase` | Opens a file, reads the catalog, lists tables, opens tables by name. |
| `MDBTableInfo` | Catalog entry: table name and definition page. |
| `MDBTable` | Table metadata and a `Sequence` of `MDBRow`. |
| `MDBColumn` | Column name, Jet type, and declared size. |
| `MDBColumnType` | Jet type enum (`boolean`, `longInteger`, `dateTime`, `memo`, …). |
| `MDBRow` | Copied row values, addressable by column name or index. |
| `MDBError` | Open, catalog, table, and column-binding failures. |

The wrapper drives these `libmdb` calls:

`mdb_open`, `mdb_read_catalog`, `mdb_read_table`, `mdb_read_columns`,
`mdb_bind_column`, `mdb_fetch_row`, `mdb_close`, plus the lifecycle and
predicate helpers `mdb_rewind_table`, `mdb_free_tabledef`, and
`mdb_is_user_table`.

## Behavior and limitations

- **Read-only.** No insert, update, or delete operations are exposed.
- **Values are display strings.** Numbers are decimal text, dates use libmdb's
  default `%m/%d/%y %H:%M:%S` format, and booleans are `"True"`/`"False"`.
- **`NULL` and `""` are indistinguishable.** libmdb's bind path writes an empty
  string for SQL `NULL`, so both surface as `""`.
- **Bound values are capped at 16 KiB.** That is libmdb's default bind size.
  Larger memo and OLE values are truncated; OLE payloads are not decoded.
- **Deleted rows are skipped** by `mdb_fetch_row`. `MDBTable.rowCount` is the
  count declared by the table definition and can be larger than the number of
  rows yielded.
- **Not thread-safe.** Use one database and its tables from a single thread.
  A `MDBTable` keeps its `MDBDatabase` alive, but must not outlive it in use.

## Rebuilding the XCFramework

The binary is reproducible from the script in `scripts/`:

```sh
brew install cmake ninja pkg-config
python3 -m venv .venv && .venv/bin/pip install meson
PATH="$PWD/.venv/bin:$PATH" ./scripts/build-xcframework.sh
```

The script downloads and statically builds:

- mdbtools 1.0.1 (`libmdb`, LGPL-2.0)
- glib 2.82.5 (LGPL-2.1)
- pcre2 10.45 (BSD-3-Clause)

with `MACOSX_DEPLOYMENT_TARGET=13.0`, merges the static archives, stages the
public headers plus a module map, and writes `Frameworks/MDB.xcframework`.

By default both `arm64` and `x86_64` are built and merged into one universal
slice. Set `MDB_ARCHS="arm64"` (or `"x86_64"`) to build a single architecture, or set
`MACOSX_DEPLOYMENT_TARGET` to change the minimum macOS version. Building the
`x86_64` objects on Apple silicon requires Rosetta 2.

## Testing

The integration test needs a small Access fixture, which is not committed:

```sh
./scripts/fetch-fixtures.sh
swift test
```

Without the fixture, the integration tests are skipped and only the failure
path is tested. The suite can also be run under Address Sanitizer:

```sh
swift test --sanitize=address
```

## Licensing

`libmdb` and glib are LGPL; pcre2 is BSD-3-Clause. This package statically
links them, so redistributing an app that uses this XCFramework carries LGPL
obligations (including the ability to relink against a modified library).
See `THIRD_PARTY_NOTICES.md` before shipping.
