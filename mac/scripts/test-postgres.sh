#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
datadrip_setup

if [[ "${DATADRIP_PG_BIN+x}" == x ]]; then
    pg_bin="$DATADRIP_PG_BIN"
else
    pg_bin=""
    for candidate in /Library/PostgreSQL/17/bin /opt/homebrew/opt/postgresql@17/bin /usr/local/opt/postgresql@17/bin; do
        if [[ -x "$candidate/initdb" && -x "$candidate/pg_ctl" ]]; then
            pg_bin="$candidate"
            break
        fi
    done
    if [[ -z "$pg_bin" ]]; then
        printf 'SKIP PostgreSQL integration: server tools unavailable. Set DATADRIP_PG_BIN to their directory.\n'
        exit 0
    fi
fi
if [[ ! -x "$pg_bin/initdb" || ! -x "$pg_bin/pg_ctl" ]]; then
    printf 'Invalid DATADRIP_PG_BIN: %s must contain executable initdb and pg_ctl.\n' "$pg_bin" >&2
    exit 1
fi

driver_path="$(python3 - "$DATADRIP_MAC_ROOT" <<'PY'
import os
from pathlib import Path
import sys

root = Path(sys.argv[1])
sys.path.insert(0, str(root / "scripts"))
from bundle_driver import find_driver

bundled = root / "build/DataDrip.app/Contents/Frameworks/libpq.5.dylib"
override = os.environ.get("DATADRIP_LIBPQ")
driver = find_driver(override) if override is not None else bundled if bundled.is_file() else find_driver(None)
print(driver.resolve() if driver else "")
PY
)"
if [[ -z "$driver_path" ]]; then
    printf 'SKIP PostgreSQL integration: libpq unavailable. Install libpq or set DATADRIP_LIBPQ.\n'
    exit 0
fi

pg_port="55439"
cluster="$(mktemp -d /private/tmp/datadrip-pg.XXXXXX)"
cleanup() {
    local test_status=$?
    trap - EXIT
    if [[ -f "$cluster/data/postmaster.pid" ]]; then
        if ! "$pg_bin/pg_ctl" -D "$cluster/data" -m immediate -w stop; then
            printf 'Could not stop the integration server. Preserving %s for diagnosis.\n' "$cluster" >&2
            exit 1
        fi
    fi
    rm -rf "$cluster"
    exit "$test_status"
}
trap cleanup EXIT
"$pg_bin/initdb" -D "$cluster/data" -A trust -U "$(id -un)" --no-locale > "$cluster/init.log"
"$pg_bin/pg_ctl" -D "$cluster/data" -l "$cluster/server.log" -o "-k $cluster -p $pg_port -c listen_addresses='' -c max_connections=10 -c shared_buffers=16MB" -w start
export DATADRIP_TEST_POSTGRES
DATADRIP_TEST_POSTGRES="$(python3 - "$cluster" "$(id -un)" "$driver_path" "$pg_port" <<'PY'
import json
import sys

cluster, username, library, port = sys.argv[1:]
print(json.dumps({"host": cluster, "port": port, "database": "postgres", "username": username,
                  "sslmode": "disable", "libraryPaths": [library]}))
PY
)"
printf 'Running PostgreSQL integration on a private Unix socket with TCP disabled.\n'
bash scripts/test.sh
