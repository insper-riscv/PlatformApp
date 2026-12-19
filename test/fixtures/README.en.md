# Test data

🌐 [Português](README.md) · [English](README.en.md)

## 1. Origin

`api/` gathers real Tools responses (`schema_version` 1) about `insper-riscv/Platform` and about an old checkout of Insper-RISC-V, both Apache 2.0. The data of the MKR Vidor 4000 board, which is GPL-3.0, is taken from `describe.json` by the generator.

## 2. Generate again

```bash
tool/generate_fixtures.sh <Tools>
```

The response about the old project (`legacy_show.json`) stays as versioned. The conditions for recording it again are in the [contribution guide](../../CONTRIBUTING.en.md).

The ASIC target responses (`asic_*.json`) come from `tool/generate_asic_fixtures.sh`, and the `build-libs` ones (`libs_*`) from `tool/generate_libs_fixtures.sh`. The scripts and the `TOOLS_REF` and `PLATFORM_SOURCE` variables, for a Tools or a Platform not yet published, are in the [contribution guide](../../CONTRIBUTING.en.md).

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
