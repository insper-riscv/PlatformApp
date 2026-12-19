#!/bin/bash
# Roda dentro do contêiner, chamado pelo fixtures_in_container.sh: os casos de erro e o migrador. Usa o
# `tools` e o ${OUT}, que aquele script exporta.
# Uso: fixtures_cases_in_container.sh errors|migrate <argumentos da função>

set -euo pipefail

#######################################
# Os erros do new-project: o projeto já existe, a placa não existe e o esquema não é suportado.
# Arguments:
#   Pasta dos projetos.
#   Pasta da base.
#   O JSON do projeto que já existe.
#######################################
errors() {
  local projects=$1
  local base=$2
  local spec=$3
  tools err_exists new-project --spec - --dir "${projects}" \
    --base "${base}" <<<"${spec}"
  tools err_unknown_board new-project --spec - --dir "${projects}" \
    --base "${base}" \
    <<<'{"schema_version":1,"name":"x","target":"fpga","board":"nope"}'
  # `err_unavailable_target.json` é de um Tools em que o alvo de simulação ainda
  # não existia; os de hoje criam os três.
  tools err_unsupported_schema new-project --spec - --dir "${projects}" \
    --base "${base}" \
    <<<'{"schema_version":2,"name":"s","target":"fpga"}'
}

#######################################
# O migrador (Tools com `project.migrate`), a partir de um projeto próprio.
# Arguments:
#   Pasta dos projetos.
#   Pasta da base.
#######################################
migrate() {
  local projects=$1
  local base=$2
  local old="${projects}/migrar"
  local new="${projects}/migrar-de0-nano"
  tools describe_migrate describe --base "${base}"
  local boards='.name == "de0-cv" or .name == "de0-nano" or .name == "de2-115"'
  jq ".data.boards |= map(select(${boards}))" \
    "${OUT}/describe_migrate.json" >"${OUT}/describe.tmp"
  mv "${OUT}/describe.tmp" "${OUT}/describe_migrate.json"
  local migrate_spec='{"schema_version":1,"name":"migrar","target":"fpga",'
  migrate_spec+='"board":"de0-cv","data":"64M",'
  migrate_spec+='"peripherals":["clint","plic","leds","display","kbd"]}'
  riscv-tools new-project --spec - --dir "${projects}" --base "${base}" \
    >/dev/null 2>&1 <<<"${migrate_spec}"
  tools migrate_dry project migrate --dir "${old}" --board de0-nano \
    --to "${new}" --base "${base}" --dry-run
  tools migrate project migrate --dir "${old}" --board de0-nano \
    --to "${new}" --base "${base}"
  tools show_migration --root "${new}/hardware" platform show \
    --platform src/cyclone-iv-e/migrar/platform.yaml
}

"$@"
