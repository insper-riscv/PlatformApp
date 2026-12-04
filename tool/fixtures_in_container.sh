#!/usr/bin/env bash
# Roda dentro do contêiner: o Tools de /work/tools e a Platform publicada.
set -euo pipefail
export UV_PROJECT_ENVIRONMENT=/tmp/venv UV_CACHE_DIR=/tmp/uv-cache
# A resposta de um riscv-tools sem os comandos JSON, se a imagem for antiga.
if ! riscv-tools describe --base /nonexistent >/dev/null 2>/work/old.txt; then
    if grep -q 'invalid choice' /work/old.txt; then cp /work/old.txt /work/out/old_image.txt; fi
fi
(cd /work/tools && uv sync -q)
export PATH=/tmp/venv/bin:${PATH}
git config --global --add safe.directory '*'
out=/work/out base=/work/base projects=/work/projects
mkdir -p "${projects}"

# Os erros saem com código 1 e o documento no stdout.
tools() {
    local name=$1
    shift
    riscv-tools "$@" >"${out}/${name}.json" 2>/dev/null || true
    jq -e . "${out}/${name}.json" >/dev/null
    printf '%-22s %s\n' "${name}" "$(jq -c '[.ok, .error.code]' "${out}/${name}.json")"
}

tools base_status_absent base status --base "${base}"
source=()
[[ -d /work/Platform ]] && source=(--source /work/Platform)
tools base_fetch base fetch --base "${base}" "${source[@]}"
tools base_status base status --base "${base}"
tools describe describe --base "${base}" --board de0-cv
# Os dados da MKR Vidor 4000 são GPL-3.0-only e ficam fora do repositório.
jq 'del(.data.boards[] | select(.name == "mkr-vidor-4000"))' "${out}/describe.json" >"${out}/describe.tmp"
mv "${out}/describe.tmp" "${out}/describe.json"
# Os pinos da DE0-CV e os sinais por tipo, para as listas de pinos.
jq '.data.boards |= map(select(.name == "de0-cv"))' "${out}/describe.json" >"${out}/describe_pins.json"

spec='{"schema_version":1,"name":"Meu Projeto","target":"fpga","board":"de0-cv","ram":"64M","peripherals":["clint","plic","ledr"],"generate":true}'
tools new_project new-project --spec - --dir "${projects}" --base "${base}" <<<"${spec}"
tools err_exists new-project --spec - --dir "${projects}" --base "${base}" <<<"${spec}"
tools err_unknown_board new-project --spec - --dir "${projects}" --base "${base}" \
    <<<'{"schema_version":1,"name":"x","target":"fpga","board":"nope"}'
# `err_unavailable_target.json` é de um Tools em que o alvo de simulação ainda
# não existia; os de hoje criam os três.
tools err_unsupported_schema new-project --spec - --dir "${projects}" --base "${base}" \
    <<<'{"schema_version":2,"name":"s","target":"fpga"}'

root="${projects}/meu-projeto/hardware" platform=src/cyclone-v/meu-projeto/platform.yaml
tools show --root "${root}" platform show --platform "${platform}"
tools check --root "${root}" platform check --platform "${platform}"
revision=$(jq -r .data.revision "${out}/show.json")
changes='[{"op":"set","path":["memory","data",0,"size"],"value":"32M"},{"op":"set","path":["peripherals","TIMER0"],"value":{"kind":"timer","base":"auto","size":32}},{"op":"delete","path":["peripherals","LEDR"]}]'
request="{\"schema_version\":1,\"revision\":\"${revision}\",\"changes\":${changes}}"
tools apply_dry --root "${root}" platform apply --platform "${platform}" --changes - --dry-run <<<"${request}"
tools err_check_failed --root "${root}" platform apply --platform "${platform}" --changes - \
    <<<'{"schema_version":1,"changes":[{"op":"delete","path":["peripherals","UART"]}]}'
tools err_stale_revision --root "${root}" platform apply --platform "${platform}" --changes - \
    <<<'{"schema_version":1,"revision":"sha256:0","changes":[]}'
tools apply --root "${root}" platform apply --platform "${platform}" --changes - <<<"${request}"

# O migrador (Tools com `project.migrate`), a partir de um projeto próprio.
old="${projects}/migrar" new="${projects}/migrar-de0-nano"
tools describe_migrate describe --base "${base}"
jq '.data.boards |= map(select(.name == "de0-cv" or .name == "de0-nano" or .name == "de2-115"))' \
    "${out}/describe_migrate.json" >"${out}/describe.tmp"
mv "${out}/describe.tmp" "${out}/describe_migrate.json"
riscv-tools new-project --spec - --dir "${projects}" --base "${base}" >/dev/null 2>&1 \
    <<<'{"schema_version":1,"name":"migrar","target":"fpga","board":"de0-cv","ram":"64M","peripherals":["clint","plic","ledr","hex","kbd"]}'
tools migrate_dry project migrate --dir "${old}" --board de0-nano --to "${new}" --base "${base}" --dry-run
tools migrate project migrate --dir "${old}" --board de0-nano --to "${new}" --base "${base}"
tools show_migration --root "${new}/hardware" platform show --platform src/cyclone-iv-e/migrar/platform.yaml

if [[ -d /work/legacy ]]; then
    tools legacy_show --root /work/legacy platform show --platform src/cyclone-v/de0-cv/platform.yaml
fi
