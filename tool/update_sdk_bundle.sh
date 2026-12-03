#!/usr/bin/env bash
# Rebuild from a reviewed SDK checkout; this never fetches or changes branches.
set -euo pipefail
if [[ $# != 1 ]]; then
    echo 'Usage: tool/update_sdk_bundle.sh /path/to/reviewed/Insper-RISC-V' >&2
    exit 2
fi
sdk_source="$(cd -- "$1" && pwd)"
app_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "${sdk_source}/.sdk/export_workspace.py" bundle \
    --sdk-root "${sdk_source}" --output "${app_root}/assets/sdk-workspace.tar.gz"
