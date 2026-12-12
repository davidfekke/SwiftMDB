#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${ROOT}/Tests/Fixtures/DateTestDatabase.mdb"

mkdir -p "$(dirname "$DEST")"

if [[ -f "$DEST" ]]; then
    echo "Fixture already present: $DEST"
    exit 0
fi

curl -fsSL -o "$DEST" \
    "https://raw.githubusercontent.com/mdbtools/mdbtestdata/master/data/DateTestDatabase.mdb"

echo "Downloaded $(du -h "$DEST" | cut -f1) fixture to $DEST"
