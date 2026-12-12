# Third-party notices

`Frameworks/MDB.xcframework` is a static library that combines the following
projects. If you redistribute a product built with this XCFramework, review
each license with your legal team.

## MDB Tools / libmdb 1.0.1

- Project: https://github.com/mdbtools/mdbtools
- License: GNU Lesser General Public License, version 2.0 (`COPYING.LIB`)
- Files in `libmdb`, `libmdbsql`, and `libmdbodbc` are LGPL; the command-line
  utilities are GPL. Only `libmdb` is bundled here.

## GLib 2.82.5

- Project: https://gitlab.gnome.org/GNOME/glib
- License: GNU Lesser General Public License, version 2.1
- Built with `-Dnls=disabled`; the small bundled proxy `libintl`
  implementation from GLib is included.

## PCRE2 10.45

- Project: https://github.com/PCRE2Project/pcre2
- License: BSD 3-Clause

## Static linking and the LGPL

The XCFramework is a static library. Distributing a binary that links LGPL code
statically generally requires that recipients can relink the application
against a modified version of the library (for example, by providing the
application's object files or a suitable shared-library build). Keep the
sources and build scripts in `scripts/` and the upstream license texts
available to satisfy that obligation.
