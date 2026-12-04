# Dados de teste

`api/` são respostas reais do Tools (`schema_version` 1) sobre a `insper-riscv/Platform` e um checkout antigo do Insper-RISC-V, os dois Apache 2.0. Os dados da placa MKR Vidor 4000, que são GPL-3.0, são tirados do `describe.json` pelo gerador. Para gerar de novo: `tool/generate_fixtures.sh <Tools> [<Insper-RISC-V>]`.

Um Tools ou uma Platform ainda não publicados entram por `TOOLS_REF=<commit>` e `PLATFORM_SOURCE=<clone>`. As respostas de hoje saíram do Tools 1.62.0 e da Platform com várias memórias.
