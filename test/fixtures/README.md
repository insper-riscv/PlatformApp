# Dados de teste

🌐 [Português](README.md) · [English](README.en.md)

## 1. Origem

`api/` reúne respostas reais do Tools (`schema_version` 1) sobre a `insper-riscv/Platform` e sobre um checkout antigo do Insper-RISC-V, os dois Apache 2.0. Os dados da placa MKR Vidor 4000, que são GPL-3.0, são tirados do `describe.json` pelo gerador.

## 2. Gerar de novo

```bash
tool/generate_fixtures.sh <Tools>
```

A resposta sobre o projeto antigo (`legacy_show.json`) fica como está versionada. As condições para gravá-la de novo estão no [guia de contribuição](../../CONTRIBUTING.md).

As respostas do alvo ASIC (`asic_*.json`) saem de `tool/generate_asic_fixtures.sh`, e as do `build-libs` (`libs_*`), de `tool/generate_libs_fixtures.sh`. Os scripts e as variáveis `TOOLS_REF` e `PLATFORM_SOURCE`, para um Tools ou uma Platform ainda não publicados, estão no [guia de contribuição](../../CONTRIBUTING.md).

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
