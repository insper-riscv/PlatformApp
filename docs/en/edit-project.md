# Edit a project

🌐 [Português](../pt-br/edit-project.md) · [English](edit-project.md)

Names in bold are translations of the labels on screen. Tools is `riscv-tools`, which generates, checks and writes the files. `platform.yaml` is the file that describes the project hardware, called the platform here.

## 1. Actions

| Action | What it does |
| :--- | :--- |
| **Check** | Validates the platform, or the pending changes, without writing |
| **Save** | Writes the changes, keeping the file comments |
| **Generate** | Writes and generates the hardware |
| **Discard** | Goes back to what is in the file |
| **Reload** | Reads the file again |

If Tools finds an error, nothing is written and the findings appear at the bottom of the screen.

## 2. Tabs

| Tab | What it shows |
| :--- | :--- |
| **Overview** | The project panel (section 3) |
| **Core** | The base, the extensions, the RISC-V profile and the parameters, in the same form as creation |
| **Memory** | The memories, in the same form as creation |
| **Peripherals** | The peripherals and the console, in the same form as creation |
| **Others** | The settings no other tab covers, in cards (section 2.1) |
| **Diagram** | The system and core diagrams (section 4) |
| **Programs** | Build, run and simulate the [programs](programs-and-board.md), and the FPGA on a board |
| **Software** | The [C, C++ and Rust applications](programs-and-board.md) |
| **ASIC** | The generation and the netlist check, only on the [ASIC target](asic-and-migration.md) |

What the forms of **Core**, **Memory** and **Peripherals** do not cover remains editable in the **All fields** block of each one. Projects in the old format show the Memory through the fields only.

### 2.1. Others tab

| Card | Content |
| :--- | :--- |
| Project | Name, board used when generating and boards of the project |
| Clocks | Frequency and phase of each clock |
| Behaviour | Console and strict access to the peripherals |
| Interrupts | Timer count, PLIC priority and the lines wired to it |
| Video | Image size and pixel format |

The paths Tools reads and writes are under **Generated files**. The **Advanced: all fields** block edits, adds and removes any field, and starts open when there is a field the cards do not show.

## 3. Overview

The tab shows the project in cards, with no form.

| Card | Content |
| :--- | :--- |
| Project summary | Name, target, board, `platform.yaml` path, unsaved changes and the last check of the session |
| Core | The base, the extensions on, the available and off ones and the resulting profile |
| Memory map | The blocks in address order, with the start and end of each, and the holes between them |
| Peripheral windows | The start address and the size of each window |
| Board resources | The family, the device and the notes of the board |
| Board pins | Name, pin, direction and whether the pin was checked, with search |

The summary card has the **Check now** button, and the **Edit** buttons lead to the tab of the subject. In a migrated project, the **Migration pending items** list appears at the top.

## 4. Diagram

The tab has three items.

| Item | What it shows |
| :--- | :--- |
| **System (from the saved file)** | The system diagram |
| **Core** | The processor diagram, which follows the extensions on the screen |
| Legend | One line per extension that is on, with what it adds (`+`) and what it changes (`~`) |

Each diagram opens fitted to the area, to be seen whole, and the zoom ranges from 0.1x to 3x.

| Gesture or button | Effect |
| :--- | :--- |
| Mouse wheel | Scrolls the page |
| Ctrl and wheel | Changes the zoom around the cursor |
| **Zoom in** and **Zoom out** | Change the zoom by 25% per click, around the center |
| **Fit to area** | Shows the whole drawing again |
| Drag | Moves the drawing |

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
