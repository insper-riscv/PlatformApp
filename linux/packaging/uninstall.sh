#!/usr/bin/env bash
# Remove o que o install.sh instalou. Os projetos, as preferências e a base ficam.
set -euo pipefail
id=br.insper.riscv.PlatformApp
data="${XDG_DATA_HOME:-${HOME}/.local/share}"
rm -rf -- "${HOME}/.local/opt/platformapp"
rm -f -- "${data}/applications/${id}.desktop" \
    "${data}/icons/hicolor/scalable/apps/${id}.svg" \
    "${HOME}/.local/bin/platformapp"
echo "PlatformApp removido."
