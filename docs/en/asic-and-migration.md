# ASIC, migration and old projects

🌐 [Português](../pt-br/asic-and-migration.md) · [English](asic-and-migration.md)

Names in bold are translations of the labels on screen. Tools is `riscv-tools`, which the app runs in the `dev_tools` Docker image. The base is the `insper-riscv/Platform` repository with its modules.

## 1. ASIC projects

The ASIC target appears in creation when the base offers it and needs Tools 1.51.0 or newer. An ASIC project has no board and gains the **ASIC** tab, which works on the saved file.

| Action | What it does |
| :--- | :--- |
| **Generate ASIC project** | Writes the top, the timing constraints, the source list and the macro manifest |
| **Check netlist** | Synthesizes the project and shows the report |

The report lists the errors, the macros, the black boxes found, the bits without reset and the cells. The check is structural; run the programs in **Simulate (GHDL/cocotb)** before considering the netlist verified.

## 2. Migrate to another board

In a saved board project, the **Migrate to another board** button, in the editor bar, creates a new project for another board. The original is not changed. The button appears when the image Tools has the `project migrate` command.

1. Choose the new board and the folder of the new project, which must not exist.
2. Click **Analyze**. The app shows what goes over and the pending items, without writing anything.
3. Click **Create the project**. It opens with the **Migration pending items** list on the first tab.
4. Resolve each pending item with one of the options, or adjust it on the indicated tab and save.

While there is a pending item marked as an error, the hardware is not generated.

## 3. Old projects

Projects with the `Insper-RISC-V/` folder use the old format. They open to check, edit and generate, with these limits.

| Part | Behavior in the old format |
| :--- | :--- |
| Changes | Tools does not derive addresses or interrupts from them; adjust by hand what follows |
| **Software** tab | Only updates the drivers of an existing C or Rust application, with the SDK installed in the project itself |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
