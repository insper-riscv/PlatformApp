#!/bin/bash
# Gera test/fixtures/api com respostas reais do Tools, dentro da imagem
# dev_tools. Vale o `origin/main` do Tools e a Platform publicada. Para um Tools
# ainda não publicado: TOOLS_REF=<commit> e PLATFORM_SOURCE=<clone da Platform>.

set -euo pipefail

main() {
  if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo 'Uso: tool/generate_fixtures.sh /caminho/Tools' \
      '[/caminho/Insper-RISC-V]' >&2
    exit 2
  fi
  local app_root
  app_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
  WORK="$(mktemp -d)"
  trap 'rm -rf -- "${WORK}"' EXIT
  mkdir -p "${WORK}/tools" "${WORK}/out"
  git -C "$1" archive "${TOOLS_REF:-origin/main}" | tar x -C "${WORK}/tools"
  if [[ $# == 2 ]]; then
    cp -a "$2" "${WORK}/legacy"
  fi
  if [[ -n ${PLATFORM_SOURCE:-} ]]; then
    git clone -q "${PLATFORM_SOURCE}" "${WORK}/Platform"
  fi
  cp "${app_root}/tool/fixtures_in_container.sh" \
    "${app_root}/tool/fixtures_cases_in_container.sh" "${WORK}/"
  docker run --rm --name platformapp-fixtures \
    --memory=4g --memory-swap=4g --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "${WORK}:/work" ghcr.io/insper-riscv/dev_tools:latest \
    bash /work/fixtures_in_container.sh
  mkdir -p "${app_root}/test/fixtures/api"
  cp "${WORK}"/out/* "${app_root}/test/fixtures/api/"
}

main "$@"
