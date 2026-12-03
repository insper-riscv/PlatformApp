#!/usr/bin/env bash
# Gera test/fixtures/api/asic_*.json com respostas reais do Tools, na imagem dev_tools.
set -euo pipefail
if [[ $# -lt 2 || $# -gt 4 ]]; then
    echo 'Uso: tool/generate_asic_fixtures.sh /caminho/Tools /caminho/Platform [/caminho/Memory /caminho/Peripherals]' >&2
    exit 2
fi
app_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf -- "${work}"' EXIT
mkdir -p "${work}/tools" "${work}/out"
# Vale o commit em HEAD de cada repositório.
git -C "$1" archive HEAD | tar x -C "${work}/tools"
git clone -q "$2" "${work}/Platform"
if [[ $# -ge 3 ]]; then
    mkdir "${work}/Memory" && git -C "$3" archive HEAD | tar x -C "${work}/Memory"
fi
if [[ $# == 4 ]]; then
    mkdir "${work}/Peripherals" && git -C "$4" archive HEAD | tar x -C "${work}/Peripherals"
fi
cp "${app_root}/tool/asic_fixtures_in_container.sh" "${work}/"
docker run --rm --name platformapp-asic-fixtures --memory=4g --memory-swap=4g \
    --user "$(id -u):$(id -g)" -e HOME=/tmp -v "${work}:/work" \
    ghcr.io/insper-riscv/dev_tools:latest bash /work/asic_fixtures_in_container.sh
cp "${work}"/out/asic_*.json "${app_root}/test/fixtures/api/"
