#!/usr/bin/env bash
# Roda dentro do contêiner: o Tools, a Platform, a Memory e os Peripherals de /work.
set -euo pipefail
export UV_PROJECT_ENVIRONMENT=/tmp/venv UV_CACHE_DIR=/tmp/uv-cache
git config --global --add safe.directory '*'
(cd /work/tools && uv sync -q)
export PATH=/tmp/venv/bin:${PATH}
out=/work/out base=/work/base projects=/work/projects
mkdir -p "${projects}"

# Os erros saem com código 1 e o documento no stdout.
tools() {
    local name=$1
    shift
    riscv-tools "$@" >"${out}/${name}.json" 2>"/work/${name}.log" || true
    jq -e . "${out}/${name}.json" >/dev/null
    printf '%-22s %s\n' "${name}" "$(jq -c '[.ok, .error.code]' "${out}/${name}.json")"
}

# As fontes do ASIC que ainda não estão nos módulos que a Platform fixa.
overlay() {
    local module
    for module in Memory Peripherals; do
        [[ -d /work/${module} ]] || continue
        tar -C "/work/${module}" -cf - --exclude=src/common src paths.yaml | tar -C "$1/${module}" -xf -
    done
}

riscv-tools base fetch --base "${base}" --source /work/Platform >/dev/null
overlay "${base}"
tools asic_describe describe --base "${base}"
# Só interessam os alvos; as placas já estão em describe.json.
jq '.data.boards = []' "${out}/asic_describe.json" >"${out}/describe.tmp"
mv "${out}/describe.tmp" "${out}/asic_describe.json"

spec='{"schema_version":1,"name":"Chip","target":"asic","peripherals":["clint","plic","timer","sw","key","display"]}'
tools asic_new_project new-project --spec - --dir "${projects}" --base "${base}" <<<"${spec}"
cd "${projects}/chip/hardware"
overlay "${PWD}"
platform=src/asic/chip/platform.yaml
tools asic_show --root . platform show --platform "${platform}"
tools asic_generate --root . asic generate --platform "${platform}"
tools asic_check --root . asic check --platform "${platform}"

# Reprovação antes da síntese: topo editado à mão.
top=src/asic/chip/chip_asic_top.vhd
echo '-- editado' >>"${top}"
tools asic_check_stale --root . asic check --platform "${platform}"
riscv-tools --root . asic generate --platform "${platform}" >/dev/null 2>&1

# Reprovação depois da síntese: os pinos com tri-state em VHDL no lugar das células.
sed -i 's#src/GPIO/asic/gpio_pads.vhd#src/GPIO/soc/gpio_pads.vhd#' Peripherals/paths.yaml
tools asic_check_failed --root . asic check --platform "${platform}"
