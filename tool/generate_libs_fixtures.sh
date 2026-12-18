#!/bin/bash
# Gera test/fixtures/api/libs_* com respostas reais do build-libs, dentro da
# imagem dev_tools. Vale o `origin/main` do Tools; para um Tools ainda não
# publicado: TOOLS_REF=<commit>.

set -euo pipefail

main() {
  if [[ $# -ne 1 ]]; then
    echo 'Uso: tool/generate_libs_fixtures.sh /caminho/Tools' >&2
    exit 2
  fi
  local app_root
  app_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
  WORK="$(mktemp -d)"
  trap 'rm -rf -- "${WORK}"' EXIT
  mkdir -p "${WORK}/tools" "${WORK}/old-tools" "${WORK}/out"
  git -C "$1" archive "${TOOLS_REF:-origin/main}" | tar x -C "${WORK}/tools"
  # O último Tools sem o build-libs, para a resposta da imagem antiga.
  git -C "$1" archive "${OLD_TOOLS_REF:-dd99c1b}" | tar x -C "${WORK}/old-tools"
  cp "${app_root}/tool/libs_fixtures_in_container.sh" \
    "${app_root}/tool/fake_libs_build.sh" "${WORK}/"
  docker run --rm --name platformapp-libs-fixtures \
    --memory=4g --memory-swap=4g --cpus=4 --user "$(id -u):$(id -g)" \
    -e HOME=/tmp -v "${WORK}:/work" ghcr.io/insper-riscv/dev_tools:latest \
    bash /work/libs_fixtures_in_container.sh
  mkdir -p "${app_root}/test/fixtures/api"
  cp "${WORK}"/out/* "${app_root}/test/fixtures/api/"
}

main "$@"
