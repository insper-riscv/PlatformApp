#!/usr/bin/env bash
# Instala o PlatformApp só para o usuário atual, sem sudo. Rode de dentro do pacote extraído.
set -euo pipefail
here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
id=br.insper.riscv.PlatformApp
data="${XDG_DATA_HOME:-${HOME}/.local/share}"
# Fora de ~/.local/share, onde o app guardaria as preferências numa pasta com o nome do executável.
target="${HOME}/.local/opt/platformapp"
desktop="${data}/applications/${id}.desktop"
icon="${data}/icons/hicolor/scalable/apps/${id}.svg"

rm -rf -- "${target}"
mkdir -p "${target}" "$(dirname -- "${desktop}")" "$(dirname -- "${icon}")" "${HOME}/.local/bin"
cp -a "${here}/app/." "${target}/"
cp "${here}/${id}.svg" "${icon}"
# Aspas e escapes do campo Exec, para pastas com espaço no nome.
exec_path="$(printf '%s' "${target}/platformapp" | sed -e 's/[\\"`$]/\\&/g' -e 's/\\/\\\\/g' -e 's/%/%%/g')"
while IFS= read -r line; do
    if [[ ${line} == Exec=* ]]; then
        printf 'Exec="%s"\n' "${exec_path}"
    else
        printf '%s\n' "${line}"
    fi
done <"${here}/${id}.desktop" >"${desktop}"
ln -sfn "${target}/platformapp" "${HOME}/.local/bin/platformapp"
echo "PlatformApp instalado em ${target}."
