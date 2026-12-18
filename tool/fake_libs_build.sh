#!/bin/bash
# Um libs-build falso, com a mesma interface do da imagem ci-elf, para testar o
# app sem gerar bibliotecas de verdade. Escreve arquivos de texto no lugar das
# bibliotecas e o stamp.json com os commits da toolchain (LIBS_PREFIX). Com
# LIBS_BUILD_FAIL, termina com status 3 e a causa no stderr.

set -euo pipefail

main() {
  local march='' mabi='' width='' out='' name
  while [[ $# -gt 1 ]]; do
    case "$1" in
      --march) march="$2" ;;
      --mabi) mabi="$2" ;;
      --width) width="$2" ;;
      --out) out="$2" ;;
      *)
        echo "libs-build: unknown option $1" >&2
        exit 2
        ;;
    esac
    shift 2
  done
  if [[ -n ${LIBS_BUILD_FAIL:-} ]]; then
    echo "libs-build: ${LIBS_BUILD_FAIL}" >&2
    exit 3
  fi
  local prefix="${LIBS_PREFIX:-/opt/riscv-foundation/riscv32-elf}"
  local sums=''
  mkdir -p "${out}"
  for name in libc.a libm.a libstdc++.a libsupc++.a; do
    echo "${name} de ${march}" >"${out}/${name}"
    sums+="${sums:+,}\"${name}\":\"$(sha256sum "${out}/${name}" | cut -d' ' -f1)\""
  done
  echo crt0 >"${out}/crt0.o"
  echo ld >"${out}/picolibc.ld"
  cat >"${out}/stamp.json" <<STAMP
{"march": "${march}", "mabi": "${mabi}", "width": ${width},
 "picolibc_commit": "$(head -n 1 "${prefix}/.picolibc.tag")",
 "gcc_commit": "$(head -n 1 "${prefix}/.tag")",
 "sha256": {${sums}}}
STAMP
}

main "$@"
