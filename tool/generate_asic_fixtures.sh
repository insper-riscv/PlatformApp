#!/bin/bash
# Gera test/fixtures/api/asic_*.json com respostas reais do Tools, na imagem
# dev_tools.

set -euo pipefail

main() {
  if [[ $# -lt 2 || $# -gt 4 ]]; then
    echo 'Uso: tool/generate_asic_fixtures.sh /caminho/Tools' \
      '/caminho/Platform [/caminho/Memory /caminho/Peripherals]' >&2
    exit 2
  fi
  local app_root
  app_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
  WORK="$(mktemp -d)"
  trap 'rm -rf -- "${WORK}"' EXIT
  mkdir -p "${WORK}/tools" "${WORK}/out"
  # Vale o commit em HEAD de cada repositório.
  git -C "$1" archive HEAD | tar x -C "${WORK}/tools"
  git clone -q "$2" "${WORK}/Platform"
  if [[ $# -ge 3 ]]; then
    mkdir "${WORK}/Memory"
    git -C "$3" archive HEAD | tar x -C "${WORK}/Memory"
  fi
  if [[ $# == 4 ]]; then
    mkdir "${WORK}/Peripherals"
    git -C "$4" archive HEAD | tar x -C "${WORK}/Peripherals"
  fi
  cp "${app_root}/tool/asic_fixtures_in_container.sh" "${WORK}/"
  docker run --rm --name platformapp-asic-fixtures \
    --memory=4g --memory-swap=4g --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "${WORK}:/work" ghcr.io/insper-riscv/dev_tools:latest \
    bash /work/asic_fixtures_in_container.sh
  cp "${WORK}"/out/asic_*.json "${app_root}/test/fixtures/api/"
}

main "$@"
