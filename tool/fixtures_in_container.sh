#!/bin/bash
# Roda dentro do contêiner: o Tools de /work/tools e a Platform publicada.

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
  riscv-tools "$@" >"${OUT}/${name}.json" 2>/dev/null || true
  jq -e . "${OUT}/${name}.json" >/dev/null
  printf '%-22s %s\n' "${name}" \
    "$(jq -c '[.ok, .error.code]' "${OUT}/${name}.json")"
}

main() {
  # A resposta de um riscv-tools sem os comandos JSON, se a imagem for antiga.
  if ! riscv-tools describe --base /nonexistent >/dev/null 2>/work/old.txt; then
    if grep -q 'invalid choice' /work/old.txt; then
      cp /work/old.txt /work/out/old_image.txt
    fi
  fi
  (cd /work/tools && uv sync -q)
  export PATH=/tmp/venv/bin:${PATH}
  git config --global --add safe.directory '*'
  mkdir -p "${PROJECTS}"

  tools base_status_absent base status --base "${BASE}"
  local source=()
  [[ -d /work/Platform ]] && source=(--source /work/Platform)
  tools base_fetch base fetch --base "${BASE}" "${source[@]}"
  tools base_status base status --base "${BASE}"
  tools describe describe --base "${BASE}" --board de0-cv
  # Os dados da MKR Vidor 4000 são GPL-3.0-only e ficam fora do repositório.
  jq 'del(.data.boards[] | select(.name == "mkr-vidor-4000"))' \
    "${OUT}/describe.json" >"${OUT}/describe.tmp"
  mv "${OUT}/describe.tmp" "${OUT}/describe.json"
  # Os pinos da DE0-CV e os sinais por tipo, para as listas de pinos.
  jq '.data.boards |= map(select(.name == "de0-cv"))' \
    "${OUT}/describe.json" >"${OUT}/describe_pins.json"

  local spec='{"schema_version":1,"name":"Meu Projeto","target":"fpga",'
  spec+='"board":"de0-cv","ram":"64M",'
  spec+='"peripherals":["clint","plic","ledr"],"generate":true}'
  tools new_project new-project --spec - --dir "${PROJECTS}" \
    --base "${BASE}" <<<"${spec}"
  tools err_exists new-project --spec - --dir "${PROJECTS}" \
    --base "${BASE}" <<<"${spec}"
  tools err_unknown_board new-project --spec - --dir "${PROJECTS}" \
    --base "${BASE}" \
    <<<'{"schema_version":1,"name":"x","target":"fpga","board":"nope"}'
  # `err_unavailable_target.json` é de um Tools em que o alvo de simulação ainda
  # não existia; os de hoje criam os três.
  tools err_unsupported_schema new-project --spec - --dir "${PROJECTS}" \
    --base "${BASE}" \
    <<<'{"schema_version":2,"name":"s","target":"fpga"}'

  local root="${PROJECTS}/meu-projeto/hardware"
  local platform=src/cyclone-v/meu-projeto/platform.yaml
  tools show --root "${root}" platform show --platform "${platform}"
  tools check --root "${root}" platform check --platform "${platform}"
  local revision
  revision=$(jq -r .data.revision "${OUT}/show.json")
  local changes='[{"op":"set","path":["memory","data",0,"size"],'
  changes+='"value":"32M"},{"op":"set","path":["peripherals","TIMER0"],'
  changes+='"value":{"kind":"timer","base":"auto","size":32}},'
  changes+='{"op":"delete","path":["peripherals","LEDR"]}]'
  local request="{\"schema_version\":1,\"revision\":\"${revision}\","
  request+="\"changes\":${changes}}"
  tools apply_dry --root "${root}" platform apply --platform "${platform}" \
    --changes - --dry-run <<<"${request}"
  local uart='{"op":"delete","path":["peripherals","UART"]}'
  tools err_check_failed --root "${root}" platform apply \
    --platform "${platform}" --changes - \
    <<<"{\"schema_version\":1,\"changes\":[${uart}]}"
  tools err_stale_revision --root "${root}" platform apply \
    --platform "${platform}" --changes - \
    <<<'{"schema_version":1,"revision":"sha256:0","changes":[]}'
  tools apply --root "${root}" platform apply --platform "${platform}" \
    --changes - <<<"${request}"

  # O migrador (Tools com `project.migrate`), a partir de um projeto próprio.
  local old="${PROJECTS}/migrar"
  local new="${PROJECTS}/migrar-de0-nano"
  tools describe_migrate describe --base "${BASE}"
  local boards='.name == "de0-cv" or .name == "de0-nano" or .name == "de2-115"'
  jq ".data.boards |= map(select(${boards}))" \
    "${OUT}/describe_migrate.json" >"${OUT}/describe.tmp"
  mv "${OUT}/describe.tmp" "${OUT}/describe_migrate.json"
  local migrate_spec='{"schema_version":1,"name":"migrar","target":"fpga",'
  migrate_spec+='"board":"de0-cv","ram":"64M",'
  migrate_spec+='"peripherals":["clint","plic","ledr","hex","kbd"]}'
  riscv-tools new-project --spec - --dir "${PROJECTS}" --base "${BASE}" \
    >/dev/null 2>&1 <<<"${migrate_spec}"
  tools migrate_dry project migrate --dir "${old}" --board de0-nano \
    --to "${new}" --base "${BASE}" --dry-run
  tools migrate project migrate --dir "${old}" --board de0-nano \
    --to "${new}" --base "${BASE}"
  tools show_migration --root "${new}/hardware" platform show \
    --platform src/cyclone-iv-e/migrar/platform.yaml

  if [[ -d /work/legacy ]]; then
    tools legacy_show --root /work/legacy platform show \
      --platform src/cyclone-v/de0-cv/platform.yaml
  fi
}

main "$@"
