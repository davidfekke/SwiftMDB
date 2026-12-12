# SwiftMDB — Swift package plan

Status: **v1.0.0 released.** This document records the agreed
design, the decisions behind it, and the work that remains.

`SwiftMDB` wraps `libmdb`, the core library of
[mdbtools](https://github.com/mdbtools/mdbtools), and exposes read-only access
to Microsoft Access databases (`.mdb`, Jet 3 / Jet 4) through Swift.

---

## 1. Confirmed decisions

| Question | Decision |
| --- | --- |
| What is `libmdb`? | mdbtools' `libmdb` (Microsoft Access reader), not Symas LMDB |
| Distribution | Self-contained **XCFramework** stored in `Frameworks/MDB.xcframework` |
| Scope | Catalog + table/column/row reading through seven `libmdb` calls |
| Platforms | macOS 13+, Apple silicon + Intel (universal XCFramework) |
| SQL engine | Out of scope (`libmdbsql` is not bundled) |
| Writing | Out of scope (read-only) |
| iOS | Out of scope for now |

Scope calls: `mdb_open`, `mdb_read_catalog`, `mdb_read_table`,
`mdb_read_columns`, `mdb_bind_column`, `mdb_fetch_row`, `mdb_close`.

Three support calls are also used because the seven alone cannot manage memory
or repeat iteration safely: `mdb_rewind_table`, `mdb_free_tabledef`,
`mdb_is_user_table`.

---

## 2. Package structure

```
SwiftMDB/
├── Package.swift                     # user-specified manifest (unchanged)
├── Frameworks/
│   └── MDB.xcframework/              # static library + headers + module map
├── Sources/
│   └── SwiftMDB/
│       ├── MDBDatabase.swift         # handle, catalog, table lookup, errors
│       ├── MDBTable.swift            # table def, binding, iteration
│       ├── MDBColumn.swift           # Jet type enum + column metadata
│       └── MDBRow.swift              # copied row values
├── Tests/
│   ├── SwiftMDBTests/SwiftMDBTests.swift
│   └── Fixtures/                     # fixture downloaded, not committed
├── scripts/
│   ├── build-xcframework.sh          # reproducible static build
│   └── fetch-fixtures.sh             # downloads the test database
├── README.md
├── THIRD_PARTY_NOTICES.md
└── plan.md
```

`Package.swift` is exactly the manifest supplied for the project:

```swift
// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SwiftMDB",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "SwiftMDB", targets: ["SwiftMDB"])
    ],
    targets: [
        .binaryTarget(name: "MDB", path: "Frameworks/MDB.xcframework"),
        .target(name: "SwiftMDB", dependencies: ["MDB"]),
        .testTarget(name: "SwiftMDBTests", dependencies: ["SwiftMDB"])
    ]
)
```

No `linkerSettings` are needed: the module map inside the XCFramework carries
the `link "iconv"` and framework directives.

---

## 3. XCFramework design

`Frameworks/MDB.xcframework` contains one universal `macos-arm64_x86_64` static
library slice.

| Component | Version | License |
| --- | --- | --- |
| mdbtools (`libmdb`) | 1.0.1 | LGPL-2.0 |
| glib | 2.82.5 | LGPL-2.1 |
| pcre2 | 10.45 | BSD-3-Clause |

All objects are compiled with:

```
-mmacosx-version-min=13.0 -arch <arm64|x86_64>
```

so the framework matches `platforms: [.macOS(.v13)]` without linker warnings.
GLib is configured with `-Dnls=disabled` (no gettext dependency) and a static,
release-only build.

### Slice layout

```
MDB.xcframework/
├── Info.plist
└── macos-arm64_x86_64/
    ├── libMDB.a          # fat archive: libmdb + glib + pcre2 + proxy libintl
    └── Headers/
        ├── mdbtools.h
        ├── glib.h
        ├── glib/…
        ├── glibconfig.h
        └── module.modulemap
```

`module.modulemap`:

```
module MDB [system] {
    header "mdbtools.h"
    link "iconv"
    link framework "Foundation"
    link framework "CoreFoundation"
    export *
}
```

`mdbtools.h` includes `<glib.h>`, so glib's public headers are staged alongside
it. The module is marked `[system]` to keep third-party header warnings out of
consumer builds.

### Build pipeline

`scripts/build-xcframework.sh` performs the whole build for each architecture
in `MDB_ARCHS` (default: `arm64 x86_64`):

1. Download mdbtools 1.0.1, glib 2.82.5, and pcre2 10.45.
2. Build pcre2 with CMake (`BUILD_SHARED_LIBS=OFF`, 8-bit only).
3. Build glib with Meson (`--default-library=static`, NLS/introspection/tests
   off, deployment target passed to C, ObjC, and link flags).
4. Configure mdbtools (`--enable-static --disable-shared --disable-man`,
   cross `--host` for the Intel slice) and build only `src/libmdb`.
5. Merge that architecture's archives with `libtool -static`.
6. Fat-merge the per-architecture archives with `lipo -create`.
7. Stage headers, write the module map, and run
   `xcodebuild -create-xcframework` with one universal `-library` entry.

Rebuild with:

```sh
python3 -m venv .venv && .venv/bin/pip install meson
PATH="$PWD/.venv/bin:$PATH" ./scripts/build-xcframework.sh
```

Building the `x86_64` objects on Apple silicon requires Rosetta 2 so the
architecture's build-time helper programs can run.

---

## 4. Public API

```swift
public final class MDBDatabase {
    public init(contentsOf url: URL) throws
    public convenience init(path: String) throws
    public let url: URL
    public private(set) var tables: [MDBTableInfo]
    public var tableNames: [String]
    public func table(named: String) throws -> MDBTable
}

public struct MDBTableInfo: Hashable, Sendable {
    public let name: String
    public let page: UInt32
}

public final class MDBTable: Sequence {
    public let name: String
    public let columns: [MDBColumn]
    public let rowCount: Int
    public func makeIterator() -> MDBRowIterator
}

public struct MDBColumn: Hashable, Sendable {
    public let name: String
    public let type: MDBColumnType
    public let size: Int
}

public enum MDBColumnType: Int32, Hashable, Sendable {
    case unknown, boolean, byte, integer, longInteger, currency, single,
         double, dateTime, binary, text, ole, memo, repID, numeric, complex
}

public struct MDBRow: Sendable {
    public let columns: [MDBColumn]
    public subscript(_ column: String) -> String?
    public subscript(index: Int) -> String?
    public var valuesByName: [String: String]
}

public enum MDBError: Error, LocalizedError, Sendable {
    case openFailed(path: String)
    case catalogUnavailable
    case tableNotFound(String)
    case tableUnreadable(String)
    case columnBindingFailed(table: String, column: String)
}
```

### How the C API is used

| Step | Call |
| --- | --- |
| Open | `mdb_open(url.path, MDB_NOFLAGS)`; closed in `deinit` |
| Catalog | `mdb_read_catalog(handle, MDB_TABLE)`, filtered by `mdb_is_user_table` |
| Table lookup | cached `MdbCatalogEntry` pointers; name match is case-insensitive |
| Table read | `mdb_read_table(entry)` then `mdb_read_columns(table)` |
| Bind | one 16 KiB buffer per column via `mdb_bind_column(table, i+1, buf, nil)` |
| Read | `mdb_rewind_table` + repeated `mdb_fetch_row` until it returns 0 |
| Cleanup | `mdb_free_tabledef` and buffer deallocation in `deinit` |

---

## 5. Behavior and constraints

- **Read-only.** No write API is exposed.
- **Strings, not typed values.** `MDBRow` returns the display strings libmdb
  produces through the bind path. Callers parse numbers and dates.
- **`NULL` conflates with `""`.** libmdb writes an empty string for `NULL` on
  the bind path; the wrapper cannot distinguish them without leaving the
  agreed call set.
- **16 KiB bind limit.** libmdb's default `bind_size`; larger memo/OLE values
  are truncated. OLE data is not decoded.
- **Deleted rows are skipped.** `rowCount` is the declared count and may exceed
  the number of yielded rows.
- **End-of-table is sticky.** Iteration stops at the first zero return;
  repeated calls after the end would re-read the last page.
- **Not thread-safe.** `MdbHandle` and `MdbTableDef` are single-threaded; the
  Swift types are deliberately non-`Sendable`.
- **Lifetime.** A table keeps its database open; tables must not be used after
  their database's last reference is released.

---

## 6. Verification

Performed on this machine (Swift 6.4.2, Xcode 27.2, arm64/macOS 26):

- `swift build` — success, no deployment-target warnings.
- `swift test` — 3 tests pass:
  - missing file throws `MDBError.openFailed`
  - catalog, column metadata, all 6 rows, and values match mdbtools' output
  - lookup is case-insensitive and repeated iteration works
- `swift test --sanitize=address` — clean.
- `swift build --triple x86_64-apple-macosx13.0` — success.
- `swift test --triple x86_64-apple-macosx13.0` builds the test bundle; SwiftPM's
  helper cannot load a foreign-arch bundle, so it was run directly:
  `arch -x86_64 xcrun xctest ...` — 3 tests pass under Rosetta.
- A C probe linked against the universal XCFramework reads the fixture
  (`tables=1 rows=6`) as both native arm64 and `arch -x86_64`.
- XCFramework is one `macos-arm64_x86_64` slice with only `minos 13.0` objects
  (`otool -arch arm64|x86_64`) and links without `linkerSettings`.

Fixture: `mdbtestdata/DateTestDatabase.mdb` (268 KiB, Jet 4, one table with six
rows) downloaded by `scripts/fetch-fixtures.sh`. It is not committed because
the upstream repository does not state a redistribution license.

---

## 7. Remaining work

1. **Typed values (optional).** Add `Int64`/`Double`/`Date` accessors by
   parsing the display strings, or by leaving the seven-call scope and reading
   raw column bytes.
2. **Large values (optional).** Raise `bind_size` and use `mdb_ole_read_full`
   for memo/OLE payloads over 16 KiB.
3. **Fixtures.** Add a permanently redistributable fixture (or generate one) so
   integration tests never skip.
4. **CI.** Build both architectures, run tests and ASan on macOS runners, and verify
   the checked-in XCFramework matches `scripts/build-xcframework.sh`.
5. **SQL engine (optional, separate product).** Wrap `libmdbsql` if querying is
   needed later.

---

## 8. Risks

| Risk | Impact | Mitigation |
| --- | --- | --- |
| LGPL static linking | Redistribution obligations | Documented in `THIRD_PARTY_NOTICES.md`; keep sources/build script |
| `x86_64` build needs Rosetta | Cannot rebuild the Intel objects on arm64 without Rosetta | Documented; the prebuilt universal slice is committed, so consumers are unaffected |
| `NULL`/empty conflation | Consumers cannot tell them apart | Documented; typed/raw access is a follow-up |
| 16 KiB truncation | Large memo/OLE values cut off | Documented; raise bind size in a future release |
| Upstream ABI/API drift | Rebuild could break the Swift overlay | Versions pinned in the build script; `Clibmdb` surface isolated behind the overlay |
| Fixture availability | Integration tests skip offline | `fetch-fixtures.sh`; future committed fixture |
