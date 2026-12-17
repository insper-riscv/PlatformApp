#!/bin/bash
# Roda dentro do contêiner: o Tools, a Platform, a Memory e os Peripherals de
# /work.

set -euo pipefail

export UV_PROJECT_ENVIRONMENT=/tmp/venv UV_CACHE_DIR=/tmp/uv-cache
readonly OUT=/work/out
readonly BASE=/work/base
readonly PROJECTS=/work/projects

#######################################
# Roda o riscv-tools, guarda o documento JSON e mostra o resumo.
# Os erros saem com código 1 e o documento no stdout.
# Arguments:
#   Nome do arquivo de saída, sem extensão.
#   Argumentos do riscv-tools.
# Outputs:
#   Escreve ${OUT}/<nome>.json e uma linha com o ok e o código de erro.
#######################################
tools() {
  local name=$1
  shift
  riscv-tools "$@" >"${OUT}/${name}.json" 2>"/work/${name}.log" || true
  jq -e . "${OUT}/${name}.json" >/dev/null
  printf '%-22s %s\n' "${name}" \
    "$(jq -c '[.ok, .error.code]' "${OUT}/${name}.json")"
}

#######################################
# Copia as fontes do ASIC que ainda não estão nos módulos que a Platform fixa.
# Arguments:
#   Pasta que contém os módulos de destino.
#######################################
overlay() {
  local module
  for module in Memory Peripherals; do
    [[ -d /work/${module} ]] || continue
    tar -C "/work/${module}" -cf - --exclude=src/common src paths.yaml \
      | tar -C "$1/${module}" -xf -
  done
}

main() {
  git config --global --add safe.directory '*'
  (cd /work/tools && uv sync -q)
  export PATH=/tmp/venv/bin:${PATH}
  mkdir -p "${PROJECTS}"

  riscv-tools base fetch --base "${BASE}" --source /work/Platform >/dev/null
  overlay "${BASE}"
  tools asic_describe describe --base "${BASE}"
  # Só interessam os alvos; as placas já estão em describe.json.
  jq '.data.boards = []' "${OUT}/asic_describe.json" >"${OUT}/describe.tmp"
  mv "${OUT}/describe.tmp" "${OUT}/asic_describe.json"

  local spec='{"schema_version":1,"name":"Chip","target":"asic",'
  spec+='"peripherals":["clint","plic","timer","switches","keys","display"]}'
  tools asic_new_project new-project --spec - --dir "${PROJECTS}" \
    --base "${BASE}" <<<"${spec}"
  cd "${PROJECTS}/chip/hardware"
  overlay "${PWD}"
  local platform=src/asic/chip/platform.yaml
  tools asic_show --root . platform show --platform "${platform}"
  tools asic_generate --root . asic generate --platform "${platform}"
  tools asic_check --root . asic check --platform "${platform}"

  # Reprovação antes da síntese: topo editado à mão.
  local top=src/asic/chip/chip_asic_top.vhd
  echo '-- editado' >>"${top}"
  tools asic_check_stale --root . asic check --platform "${platform}"
  riscv-tools --root . asic generate --platform "${platform}" >/dev/null 2>&1

  # Reprovação depois da síntese: os pinos com tri-state em VHDL no lugar das
  # células.
  sed -i 's#src/GPIO/asic/gpio_pads.vhd#src/GPIO/soc/gpio_pads.vhd#' \
    Peripherals/paths.yaml
  tools asic_check_failed --root . asic check --platform "${platform}"
}

main "$@"
