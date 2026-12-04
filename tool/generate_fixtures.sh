#!/usr/bin/env bash
# Gera test/fixtures/api com respostas reais do Tools, dentro da imagem dev_tools.
# Vale o `origin/main` do Tools e a Platform publicada. Para um Tools ainda não
# publicado: TOOLS_REF=<commit> e PLATFORM_SOURCE=<clone da Platform>.
set -euo pipefail
if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo 'Uso: tool/generate_fixtures.sh /caminho/Tools [/caminho/Insper-RISC-V]' >&2
    exit 2
fi
app_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "${work}"' EXIT
mkdir -p "${work}/tools" "${work}/out"
git -C "$1" archive "${TOOLS_REF:-origin/main}" | tar x -C "${work}/tools"
if [[ $# == 2 ]]; then
    cp -a "$2" "${work}/legacy"
fi
if [[ -n ${PLATFORM_SOURCE:-} ]]; then
    git clone -q "${PLATFORM_SOURCE}" "${work}/Platform"
fi
cp "${app_root}/tool/fixtures_in_container.sh" "${work}/"
docker run --rm --name platformapp-fixtures --memory=4g --memory-swap=4g \
    --user "$(id -u):$(id -g)" -e HOME=/tmp -v "${work}:/work" \
    ghcr.io/insper-riscv/dev_tools:latest bash /work/fixtures_in_container.sh
mkdir -p "${app_root}/test/fixtures/api"
cp "${work}"/out/* "${app_root}/test/fixtures/api/"
