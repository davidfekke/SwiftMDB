#!/usr/bin/env bash
#
# Builds Frameworks/MDB.xcframework from source for arm64 and x86_64.
#
# The XCFramework statically links:
#   - mdbtools 1.0.1  (libmdb, LGPL-2.0)
#   - glib 2.82.5     (LGPL-2.1)
#   - pcre2 10.45     (BSD-3-Clause)
#
# Requirements: Xcode command line tools, cmake, ninja, pkg-config, and meson
# (pip install meson). Internet access is needed for the first build.
#
# Usage:
#   ./scripts/build-xcframework.sh
#   MDB_ARCHS="arm64" ./scripts/build-xcframework.sh
#   MDB_ARCHS="x86_64" ./scripts/build-xcframework.sh
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${ROOT}/.build/xcframework"
SRC="${WORK}/src"
OUTPUT="${ROOT}/Frameworks/MDB.xcframework"

DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-13.0}"
ARCHS="${MDB_ARCHS:-arm64 x86_64}"

GLIB_VERSION="${GLIB_VERSION:-2.82.5}"
GLIB_SERIES="${GLIB_VERSION%.*}"
PCRE2_VERSION="${PCRE2_VERSION:-10.45}"
MDBTOOLS_VERSION="${MDBTOOLS_VERSION:-1.0.1}"

require() {
    command -v "$1" >/dev/null 2>&1 || {
        echo "error: '$1' is required but was not found on PATH" >&2
        exit 1
    }
}

require curl
require cmake
require ninja
require pkg-config
require xcodebuild
require meson

for ARCH in $ARCHS; do
    case "$ARCH" in
        arm64|x86_64) ;;
        *)
            echo "error: unsupported architecture '$ARCH' (use arm64 or x86_64)" >&2
            exit 1
            ;;
    esac
done

FIRST_ARCH="${ARCHS%% *}"

echo "==> Building MDB.xcframework (macOS ${DEPLOYMENT_TARGET}; ${ARCHS})"

rm -rf "$WORK" "$OUTPUT"
mkdir -p "$SRC" "$(dirname "$OUTPUT")"
cd "$SRC"

echo "==> Downloading sources"
curl -fsSL -o "mdbtools-${MDBTOOLS_VERSION}.tar.gz" \
    "https://github.com/mdbtools/mdbtools/releases/download/v${MDBTOOLS_VERSION}/mdbtools-${MDBTOOLS_VERSION}.tar.gz"
curl -fsSL -o "pcre2-${PCRE2_VERSION}.tar.gz" \
    "https://github.com/PCRE2Project/pcre2/releases/download/pcre2-${PCRE2_VERSION}/pcre2-${PCRE2_VERSION}.tar.gz"
curl -fsSL -o "glib-${GLIB_VERSION}.tar.xz" \
    "https://download.gnome.org/sources/glib/${GLIB_SERIES}/glib-${GLIB_VERSION}.tar.xz"

tar xzf "mdbtools-${MDBTOOLS_VERSION}.tar.gz"
tar xzf "pcre2-${PCRE2_VERSION}.tar.gz"
tar xJf "glib-${GLIB_VERSION}.tar.xz"

for ARCH in $ARCHS; do
    ARCH_WORK="$WORK/$ARCH"
    PREFIX="$ARCH_WORK/prefix"
    MIN_FLAGS="-mmacosx-version-min=${DEPLOYMENT_TARGET} -arch ${ARCH}"
    mkdir -p "$PREFIX"

    if [[ "$ARCH" == "x86_64" ]]; then
        HOST_TRIPLE="x86_64-apple-darwin"
    else
        HOST_TRIPLE="aarch64-apple-darwin"
    fi

    echo "==> [${ARCH}] Building pcre2 (static)"
    cmake -S "pcre2-${PCRE2_VERSION}" -B "build-pcre2-${ARCH}" \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" \
        -DCMAKE_BUILD_TYPE=Release \
        -DBUILD_SHARED_LIBS=OFF \
        -DPCRE2_BUILD_PCRE2_8=ON \
        -DPCRE2_BUILD_PCRE2_16=OFF \
        -DPCRE2_BUILD_PCRE2_32=OFF \
        -DPCRE2_BUILD_PCRE2GREP=OFF \
        -DPCRE2_BUILD_TESTS=OFF \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
        -DCMAKE_OSX_ARCHITECTURES="$ARCH"
    cmake --build "build-pcre2-${ARCH}" --parallel
    cmake --install "build-pcre2-${ARCH}"

    echo "==> [${ARCH}] Building glib (static, no translation framework)"
    export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
    export MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"

    meson setup "build-glib-${ARCH}" "glib-${GLIB_VERSION}" \
        --prefix="$PREFIX" \
        --buildtype=release \
        --default-library=static \
        -Dnls=disabled \
        -Dintrospection=disabled \
        -Dtests=false \
        -Ddocumentation=false \
        -Dman-pages=disabled \
        -Dselinux=disabled \
        -Dlibmount=disabled \
        -Dglib_debug=disabled \
        -Dc_args="$MIN_FLAGS" \
        -Dobjc_args="$MIN_FLAGS" \
        -Dobjcpp_args="$MIN_FLAGS" \
        -Dc_link_args="$MIN_FLAGS" \
        -Dobjc_link_args="$MIN_FLAGS" \
        -Dobjcpp_link_args="$MIN_FLAGS"

    # GLib probes for functions using the host SDK, ignoring our deployment
    # target. On an SDK that declares pipe2() (macOS 27+) this defines
    # HAVE_PIPE2, so g_unix_open_pipe() calls a symbol that does not exist on
    # macOS 13-26. That leaves an undefined _pipe2 in the archive: linking
    # fails on older SDKs and dyld fails on older systems. Force the portable
    # pipe()+fcntl() fallback instead.
    if grep -q '^#define HAVE_PIPE2 1$' "build-glib-${ARCH}/config.h"; then
        sed -i '' 's/^#define HAVE_PIPE2 1$/#undef HAVE_PIPE2/' \
            "build-glib-${ARCH}/config.h"
        echo "    forced HAVE_PIPE2 off (pipe2 is macOS 27+ only)"
    fi

    meson compile -C "build-glib-${ARCH}"
    meson install -C "build-glib-${ARCH}"

    echo "==> [${ARCH}] Building mdbtools (static libmdb)"
    MDB_SRC="$ARCH_WORK/mdbtools-${MDBTOOLS_VERSION}"
    cp -R "mdbtools-${MDBTOOLS_VERSION}" "$MDB_SRC"
    (
        cd "$MDB_SRC"
        PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" \
        MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
        ./configure \
            --prefix="$PREFIX" \
            --host="$HOST_TRIPLE" \
            --enable-static \
            --disable-shared \
            --disable-man \
            CFLAGS="-O2 $MIN_FLAGS" \
            LDFLAGS="$MIN_FLAGS"
        make -C src/libmdb --jobs=8
    )

    echo "==> [${ARCH}] Merging static archives"
    libtool -static -o "$ARCH_WORK/libMDB.a" \
        "$MDB_SRC/src/libmdb/.libs/libmdb.a" \
        "$PREFIX/lib/libglib-2.0.a" \
        "$PREFIX/lib/libpcre2-8.a" \
        "$PREFIX/lib/libintl.a"

    lipo -info "$ARCH_WORK/libMDB.a" | grep -q "$ARCH" || {
        echo "error: merged archive for ${ARCH} has the wrong architecture" >&2
        exit 1
    }

    # Guard against symbols that postdate the deployment target. pipe2() is the
    # one GLib can pick up by accident; see the HAVE_PIPE2 handling above.
    if nm -u "$ARCH_WORK/libMDB.a" 2>/dev/null | grep -qw '_pipe2'; then
        echo "error: ${ARCH} archive references pipe2 (macOS 27+ only);" \
             "refusing to ship an artifact that breaks on macOS ${DEPLOYMENT_TARGET}-26" >&2
        exit 1
    fi
done

echo "==> Staging public headers"
HEADERS="$WORK/Headers"
mkdir -p "$HEADERS"
cp "$WORK/$FIRST_ARCH/mdbtools-${MDBTOOLS_VERSION}/include/mdbtools.h" "$HEADERS/"
cp "$WORK/$FIRST_ARCH/prefix/include/glib-2.0/glib.h" "$HEADERS/"
cp -R "$WORK/$FIRST_ARCH/prefix/include/glib-2.0/glib" "$HEADERS/"
cp "$WORK/$FIRST_ARCH/prefix/lib/glib-2.0/include/glibconfig.h" "$HEADERS/"

cat > "$HEADERS/module.modulemap" <<'EOF'
module MDB [system] {
    header "mdbtools.h"
    link "iconv"
    link framework "Foundation"
    link framework "CoreFoundation"
    export *
}
EOF

echo "==> Creating universal archive"
UNIVERSAL="$WORK/universal"
mkdir -p "$UNIVERSAL"
ARCH_LIBS=()
for ARCH in $ARCHS; do
    ARCH_LIBS+=("$WORK/$ARCH/libMDB.a")
done

if [[ ${#ARCH_LIBS[@]} -eq 1 ]]; then
    cp "${ARCH_LIBS[0]}" "$UNIVERSAL/libMDB.a"
else
    lipo -create "${ARCH_LIBS[@]}" -output "$UNIVERSAL/libMDB.a"
fi
lipo -info "$UNIVERSAL/libMDB.a"

echo "==> Creating XCFramework"
xcodebuild -create-xcframework \
    -library "$UNIVERSAL/libMDB.a" \
    -headers "$HEADERS" \
    -output "$OUTPUT"

echo "==> Done: $OUTPUT"
