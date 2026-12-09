#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
datadrip_setup
configuration="${1:-debug}"
datadrip_swift build -c "$configuration"
binary_dir="$(datadrip_swift build -c "$configuration" --show-bin-path)"
python3 scripts/package_app.py --binary "$binary_dir/DataDrip"
