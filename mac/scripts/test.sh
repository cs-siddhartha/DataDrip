#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/common.sh"
datadrip_setup
python3 -m unittest discover -s scripts/tests -v
datadrip_swift test "$@"
