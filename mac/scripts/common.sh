#!/bin/bash

# The sandbox cannot write Xcode's default caches; build and test must select the same toolchain.
datadrip_setup() {
    local script_directory
    script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    export DATADRIP_MAC_ROOT="$(dirname "$script_directory")"
    cd "$DATADRIP_MAC_ROOT"
    if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
        export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    fi
    export CLANG_MODULE_CACHE_PATH="$DATADRIP_MAC_ROOT/.build/ModuleCache"
    export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
}

datadrip_swift() {
    local operation="$1"
    shift
    swift "$operation" --disable-sandbox --cache-path "$DATADRIP_MAC_ROOT/.build/cache" "$@"
}
