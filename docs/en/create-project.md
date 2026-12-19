# Create a project

🌐 [Português](../pt-br/create-project.md) · [English](create-project.md)

Names in bold are translations of the labels on screen. Tools is `riscv-tools`, which generates, checks and writes the project files. The base is the `insper-riscv/Platform` repository with its four modules.

## 1. Start screen

The start screen has two modes, **Create project** and **Open existing**. To open, give the **Project folder** (or use **Choose**) and click **Open**.

The folder where new projects are created starts at `~/Insper-Projects`. The last one chosen is kept in the preferences.

## 2. The four pages

Use **Next** and **Back**, or click the page name.

| Page | What you choose |
| :--- | :--- |
| **Start** | Name, folder (**Create inside**), target, board and languages |
| **Core** | The base and the processor extensions |
| **Memory** | Address bus, memories and caches |
| **Peripherals** | The peripherals and the pins of each one |

### 2.1. Start

The tags show what the board has. Tick the languages (C, C++ and Rust) you want to prepare; each one gets its own folder in `software/`. The targets shown as unavailable are the ones the Tools version does not create.

### 2.2. Core

A new project starts with no extension ticked. The ones that the memory or the bus require stay on and locked; see [the extensions the app turns on by itself](memory.md).

Below the extensions are the profile and the parameters of the core, with the options that the `riscv-tools` of the image reports.

| Item | What it does |
| :--- | :--- |
| **Perfil RISC-V** | Declares `RVI20U32`, `MC100-32` or `MC200-32`, shows what is missing and **Ligar o que falta** adjusts the base, the extensions and the parameters |
| Parameters | Choose the multiply and divide circuits, the PMP entries, debug and trace |

A parameter marked as **Ainda sem hardware** is disabled.

### 2.3. Memory

Adjust the address bus, the boot memory (BOOT_MEMORY) and the caches. For the instruction and data memories, adjust the type, the address and the size.

| Rule | Value |
| :--- | :--- |
| BOOT_MEMORY size | From 512 B to 128 MB, limited by the FPGA internal memory |
| Order in the map | BOOT_MEMORY at address zero, then the instructions and then the data |

In a new board project, the initial values are these.

| Item | Initial value |
| :--- | :--- |
| BOOT_MEMORY | 2K |
| Instructions and data | **Core internal RAM**, in RAM blocks |
| Caches | Off |
| **A/B banks** | On |

With **A/B banks** off, the program uses the whole instruction memory and the boot jumps straight to it. The switch needs Tools 1.55.0 or newer. See the details in [Memory](memory.md).

### 2.4. Peripherals

Add, adjust or remove peripherals. Under **Board pins per signal**, choose the pin of each signal or keep the board default. Check with **Check** and click **Create project**. **Cancel** stops the operation in progress.

A grouped peripheral (LEDs, switches, buttons, display and GPIO) can be added again while there is a free pin. The new block takes the free pins and has its own address.

## 3. The draft

When leaving the first page, Tools assembles a draft of the project in a temporary `.criando-*` folder, and the other pages edit that draft. **Create project** writes the choices, generates the hardware and moves the project to the chosen folder.

When the local base falls behind, the first page warns and offers **Update the base**.

Closing the window also cancels what is in progress, and the app stops the container and deletes the temporary folder before exiting. If the process is killed, clean up by hand.

1. Delete the `.criando-*` folder left in the projects folder.
2. Stop the `platformapp-*` container shown by `docker ps`.

## 4. Project folders

```text
my-project/
├── project.yaml
├── README.md
├── rt                         # riscv-tools with the computer's Quartus
├── software/<c|cpp|rust>/     # one folder per ticked language
└── hardware/
    ├── Platform/  Common-Components/  Core/  Memory/  Peripherals/
    ├── src/<family>/<name>/platform.yaml
    └── tests/                 # project programs (c and asm)
```

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
