#!/bin/bash
# Roda dentro do contêiner: o build-libs do Tools de /work/tools sobre a
# toolchain da imagem, com o libs-build falso no lugar do da ci-elf.

set -euo pipefail

export UV_PROJECT_ENVIRONMENT=/tmp/venv UV_CACHE_DIR=/tmp/uv-cache
readonly OUT=/work/out
readonly ROOT=/work/hardware

#######################################
# Roda o build-libs, guarda o documento JSON e mostra o resumo.
# Arguments:
#   Nome do arquivo de saída, sem extensão.
#   Opções do build-libs.
# Outputs:
#   Escreve ${OUT}/<nome>.json e uma linha com o ok e a origem.
#######################################
libs() {
  local name=$1
  shift
  riscv-tools --root "${ROOT}" build-libs --platform platform.yaml --json \
    "$@" >"${OUT}/${name}.json" || true
  jq -e . "${OUT}/${name}.json" >/dev/null
  printf '%-18s %s\n' "${name}" \
    "$(jq -c '[.ok, .data.source, .data.folder, .error]' "${OUT}/${name}.json")"
}

#######################################
# Escreve a plataforma de um núcleo RV32 com as extensões dadas.
# Arguments:
#   Lista YAML das extensões.
#######################################
core() {
  printf 'core:\n  xlen: 32\n  base: I\n  extensions: %s\n' "$1" \
    >"${ROOT}/platform.yaml"
}

main() {
  # A resposta de um Tools anterior ao build-libs, que só vai no stderr.
  (cd /work/old-tools && UV_PROJECT_ENVIRONMENT=/tmp/old-venv uv sync -q)
  /tmp/old-venv/bin/riscv-tools build-libs --dry-run \
    >/dev/null 2>"${OUT}/libs_old_image.txt" || true
  grep -q 'invalid choice' "${OUT}/libs_old_image.txt"

  (cd /work/tools && uv sync -q)
  export PATH=/tmp/venv/bin:${PATH}
  mkdir -p "${ROOT}" /tmp/bin
  install -m 755 /work/fake_libs_build.sh /tmp/bin/libs-build

  core '[M]'
  libs libs_image --dry-run
  core '[M, Zca, Zcb, Zcmp]'
  libs libs_missing --dry-run
  libs libs_no_builder --libs-build /nonexistent/libs-build
  LIBS_BUILD_FAIL='the picolibc build failed' libs libs_failed \
    --libs-build /tmp/bin/libs-build
  libs libs_generated --libs-build /tmp/bin/libs-build
  libs libs_cached --dry-run
}

main "$@"
