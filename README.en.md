# PlatformApp

🌐 [Português](README.md) · [English](README.en.md)

Flutter application for Linux that creates and edits Insper-RISC-V projects. The choices are the user's; `riscv-tools` generates, checks and writes the files, and the app runs it in the `dev_tools` Docker image.

The interface is in Portuguese; the bold names in this document are translations of the labels on screen.

## 1. Install

### 1.1. Requirements

1. Linux x86_64 with glibc 2.34 or newer and GTK 3.
2. Docker, and your user allowed to run containers (`docker run hello-world` works without `sudo`).
3. Internet access on the first launch, to download the `dev_tools` image and the base.
4. The `dev_tools` image with Tools 1.49.0 or newer. With an older image the app warns and stops. Features that the image `describe` does not report stay hidden.

### 1.2. Build the package

On a machine with Flutter 3.50, in the repository folder:

```bash
tool/build_package.sh
```

The files land in `dist/`: the `tar.gz`, the `.deb` (when `dpkg-deb` is present) and `SHA256SUMS`. To use a Flutter outside the `PATH`, pass `FLUTTER=/path/bin/flutter`. The package requires a glibc at least as new as the one the executable asks for, so build on a distribution as old as the oldest one it will run on.

### 1.3. Install the package

Check what you received:

```bash
sha256sum -c SHA256SUMS --ignore-missing
```

Then use one of the two formats.

| Format | Install | Remove |
| :--- | :--- | :--- |
| `.deb`, for all users | `sudo apt install ./platformapp_*_amd64.deb` | `sudo apt remove platformapp` |
| `tar.gz`, for your user only, in `~/.local/opt/platformapp` | extract and run `./install.sh` | `./uninstall.sh` from the extracted folder |

The app appears in the menu as **PlatformApp**. From the terminal the command is `platformapp`; with the `tar.gz` it lives in `~/.local/bin`, which must be in the `PATH`.

Removing the app keeps the projects, the preferences and the downloaded base.

### 1.4. First launch

1. Open the app and wait for the `dev_tools` image download, which takes a few minutes.
2. Wait for the base to be ready. The base is `insper-riscv/Platform` with its four modules, kept in `~/.cache/riscv-tools/base`.

### 1.5. Screens with different scales

On Wayland, with screens of different scales (for example 125% on one and 100% on the other), the app draws without the GPU so that the interface comes out the right size on all of them. If a screen of another scale is connected while the app is open and the interface looks too large or too small, close and reopen the app.

## 2. Create a project

The start screen has two modes, **Create project** and **Open existing**. To open, give the **Project folder** (or use **Choose**) and click **Open**. The folder where new projects are created starts at `~/Insper-Projects`, and the last one chosen is kept in the preferences.

Creation has four pages. Use **Next** and **Back**, or click the page name.

1. **Start:** give a name, choose the folder (**Create inside**), the target and the board. The tags show what the board has. Tick the languages (C, C++ and Rust) you want to prepare; each one gets its own folder in `software/`.
2. **Core:** choose the base and the extensions. A new project starts with no extension ticked. The ones that the memory or the bus require stay on and locked (section 3.9).
3. **Memory:** adjust the address bus, the boot memory, the type, the address and the size of the instruction and data memories, and the caches. The boot memory ranges from 512 B to 128 MB, limited by the FPGA internal memory, and always starts at zero; the instructions come after it and the data after the instructions. In a new board project, the BOOT_MEMORY has 2K, the instructions and the data sit in the Core internal RAM, in RAM blocks, and the caches come off. On a board, the **A/B banks** switch comes on; when off, the program uses the whole instruction memory and the boot jumps straight to it (section 3.10). The switch needs Tools 1.55.0 or newer.
4. **Peripherals:** add, adjust or remove peripherals (under **Board pins per signal**, choose the pin of each signal or keep the board default), check with **Check** and click **Create project**. **Cancel** stops the operation in progress. A grouped peripheral (LEDs, switches, buttons, display and GPIO) can be added again while there is a free pin. The new block takes the free pins and has its own address.

When leaving the first page, Tools assembles a draft of the project in a temporary `.criando-*` folder, and the other pages edit that draft. **Create project** writes the choices, generates the hardware and moves the project to the chosen folder.

When the local base falls behind, the first page warns and offers **Update the base**.

Closing the window also cancels what is in progress: the app stops the container and deletes the temporary folder before exiting. If the process is killed, delete by hand the `.criando-*` folder left in the projects folder and stop the `platformapp-*` container shown by `docker ps`.

The targets shown as unavailable are the ones the Tools version does not create.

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

## 3. Edit

| Action | What it does |
| :--- | :--- |
| Check | Validates the platform, or the pending changes, without writing |
| Save | Writes the changes, keeping the file comments |
| Generate | Writes and generates the hardware |
| Discard | Goes back to what is in the file |
| Reload | Reads the file again |

If Tools finds an error, nothing is written and the findings appear at the bottom of the screen.

The editor has one tab for each subject.

| Tab | What it shows |
| :--- | :--- |
| Overview | The project panel (section 3.7) |
| Core | The base and the extensions, in the same form as creation |
| Memory | The memories, in the same form as creation |
| Peripherals | The peripherals and the console, in the same form as creation |
| Others | The `platform.yaml` sections that no other tab covers, editable field by field |
| Diagram | The system and core diagrams (section 3.8) |
| Programs | Build, run and simulate the programs, and the FPGA on a board (sections 3.3 and 5) |
| Software | The C, C++ and Rust applications (section 3.5) |
| ASIC | The generation and the netlist check, only on the ASIC target (section 3.4) |

What the forms of **Core**, **Memory** and **Peripherals** do not cover remains editable in the **All fields** block of each one. Projects in the old format show the Memory through the fields only.

The types on each side, where each one applies and how many fit come from the board `describe` (`memory_support`). With a Tools image that does not report it, the memory type is only displayed.

| Selector group | Type | Note |
| :--- | :--- | :--- |
| Core internal RAM | RAM blocks, inside the Core, no cache | For instructions it works alone or as the first of several; for data, alone or among several, in any position |
| Core internal RAM | LUTs, inside the Core, no cache | Appears when `limits.onchip_storage` and the board `storage` carry `lut`; writes `storage: lut` |
| Memory simulated on the FPGA | RAM blocks or LUTs, on the bus, with the delay of a chip | LUTs hold a few KB and appear when Tools offers them |
| Board chips | NOR FLASH, SDRAM and SRAM | Only the chips the board has |

The LUT memory warnings come from `memory_support.logic` and are only help: what fits in LUTs, that without MLAB the first instruction memory is a ROM and only changes by generating the bitstream again, and that JTAG cannot reach the data RAM in LUTs. Nothing is refused by the app; the Tools `fit` is what checks the fit.

When `limits.boot_storage` carries `lut`, the BOOT_MEMORY card gains the **Keep the BOOT_MEMORY in LUTs** switch, which writes `memory.boot.storage: lut`. In RAM blocks, the default, nothing is written. A base without these fields only offers RAM blocks.

### 3.1. Several memories

The **instruction memory** and **data memory** buttons add memories after the first one, and each can be removed. They require a base whose Memory module has the address range decoder.

1. The first instruction memory sits right after the BOOT_MEMORY. The following ones start where the previous ends, or at the written address. After a first one inside the Core, the second starts at the end of the power-of-two window that covers the BOOT_MEMORY and that memory. The app warns when a gap is left.
2. The data sits at consecutive addresses (or free ones, see below). The one at the highest address holds `stdout`, `tohost`, `fromhost` and the stack.
3. All instructions come before the data. When needed, the app pushes the RAM.
4. Each side has one cache, in the first memory that accepts it. With the first instruction memory inside the Core, the cache goes in the next memory. The initial size comes from the base (4096 bits on the FPGA target).
5. A memory that is not written with the board already on carries that warning, as does the LUT one in the data, which JTAG cannot reach.

When `limits.data_free_base` is true, the data memories are free like the instruction ones: each gets the **Start address** field, in any order of the list. When empty, it follows the previous one (the first starts at `0x40000000`, or at the next MiB after the instructions). The only rule of the app is the address one: BOOT at 0, the first instruction memory right after it, and the others free. Tools refuses overlap and a base that is not a multiple of 1 KiB, and `fit` and `check` give the physical limits.

1. What lies between two data memories is a hole, which reads zero and discards writes without an access fault. The app shows it between the memories and in the address map on the side, in address order (start and end of each memory), read from `resolved.holes` and `resolved.memories` of `platform show` when the file is saved, and computed from what is on screen when there is a pending change.
2. The roles (`resolved.data_roles`) appear on each memory: the highest address holds `stdout`, `tohost`, `fromhost` and the stack; the cache sits on the first that is not `onchip`; `fetch` sits on the one that turns it on.
3. The memories outside the chain attached to the program appear in `.specs` and in `rv32_platform.h` as `__data<n>` and `RV32_DATA<n>_BASE`, and the program uses these symbols (for example `extern char __data0[];`).
4. Without this limit, the app keeps the data contiguous, with the `base` only on the first.

A large program, such as DOOM, uses the first instruction memory inside the Core, the second in the SDRAM and the data in the same SDRAM.

### 3.2. Split chip

With instructions and data in the same chip (SDRAM or SRAM), the **Split** block appears. The data sits at the start of the chip and the instructions at the top. Change the size of one side and the other gets the rest. On the instruction side, the beginning that matches what comes before it in the map, such as the BOOT_MEMORY, stays unused. On a 64 MB chip, 4M of instructions and 60M of data give a program of 4M minus the BOOT.

### 3.3. Video and programs

On the VGA video card, **Video mode** lists the board modes. Not every mode has a pixel clock that the PLL can make from the project clocks, and Tools refuses the ones that do not.

The **Programs** tab has **Build**, which builds the project programs (`tests/c` and `tests/asm`), and **Run in Spike**, which runs them in Spike. On the simulation and ASIC targets, **Simulate (GHDL/cocotb)** runs them on the hardware. A project created with a language ticked already brings the `tests/c/ola` program.

### 3.4. ASIC projects

The ASIC target appears in creation when the base offers it and needs Tools 1.51.0 or newer in the `dev_tools` image. An ASIC project has no board and gains the **ASIC** tab, which works on the saved file.

| Action | What it does |
| :--- | :--- |
| Generate ASIC project | Writes the top, the timing constraints, the source list and the macro manifest |
| Check netlist | Synthesizes the project and shows the report |

The report lists the errors, the macros, the black boxes found, the bits without reset and the cells. The check is structural; run the programs in **Simulate (GHDL/cocotb)** before considering the netlist verified.

### 3.5. C, C++ or Rust application

In a new project, the **Software** tab creates the applications in C, C++ and Rust, each in `software/<c|cpp|rust>`, with the base SDK (`hardware/Platform/sdk`) and the drivers of the platform peripherals. After **Generate**, the drivers are updated; **Update drivers** updates them at any time.

1. In the language you want, click **Create in C**, **Create in C++** or **Create in Rust**. The ones ticked at project creation are already created.
2. Click **Open in VS Code** and choose **Reopen in Container**.
3. Use the `RV32:` tasks. The guide is in `hardware/Platform/sdk/README.md`.

The application requires an RV32I core, instruction memory, data memory and the reserved areas `stdout`, `tohost` and `fromhost`.

### 3.6. Migrate to another board

In a saved board project, the **Migrate to another board** button, in the editor bar, creates a new project for another board. The original is not changed. The button appears when the image `riscv-tools` has `project migrate`.

1. Choose the new board and the folder of the new project, which must not exist.
2. Click **Analyze**. The app shows what goes over and the pending items, without writing anything.
3. Click **Create the project**. It opens with the **Migration pending items** list on the first tab.
4. Resolve each pending item with one of the options, or adjust it on the indicated tab and save.

While there is a pending item marked as an error, the hardware is not generated.

### 3.7. Overview

The tab shows the project in cards, with no form.

| Card | Content |
| :--- | :--- |
| Project summary | Name, target, board, the `platform.yaml` path, whether there are unsaved changes and the result of the last check in this session, with the **Check now** button |
| Core | The base, the extensions on, the available and off ones and the resulting profile, with the **Edit** button |
| Memory map | The blocks in address order, with the start and end of each, and the holes between them |
| Peripheral windows | The start address and the size of each window |
| Board resources | The family, the device and the notes of the board |
| Board pins | Name, pin, direction and whether the pin was checked, with search |

In a migrated project, the **Migration pending items** list appears at the top. The **Edit** buttons lead to the tab of the subject.

### 3.8. Diagram

The tab has the **System (from the saved file)** diagram, the **Core** diagram, which follows the extensions on the screen, and a legend with one line per extension that is on. Each line lists what the extension adds (`+`) and what it changes (`~`).

Each diagram opens fitted to the area, to be seen whole, and the zoom ranges from 0.1x to 3x.

| Gesture or button | Effect |
| :--- | :--- |
| Mouse wheel | Scrolls the page |
| Ctrl and wheel | Changes the zoom around the cursor |
| **Zoom in** and **Zoom out** | Change the zoom by 25% per click, around the center |
| **Fit to area** | Shows the whole drawing again |
| Drag | Moves the drawing |

### 3.9. Extensions the app turns on by itself

Tools refuses a platform that needs an extension and does not have it, so the app turns the extension on as soon as a memory or bus choice requires it. Two extensions fall in this case.

| Extension | What it does | The app turns it on when |
| :--- | :--- | :--- |
| Zifencei | Provides the `fence.i` instruction, which synchronizes instruction fetch | There is an instruction cache, an instruction memory on the bus or a data RAM that instruction fetch reaches (`fetch`); a data-only cache does not count |
| AccessFaults, with Zicsr | Raises an access fault for addresses outside the map; Zicsr brings the control and status registers it uses | The address bus has fewer bits than the core XLEN |

Fetch can hold a copy of the code older than the one the BOOT_MEMORY wrote, and only `fence.i` makes it see the new one. In the **Core** tab (and in the **Core** page of creation), each extension turned on this way appears ticked and locked, with the reason. The app never turns an extension off; when the reason goes away, it stays ticked but loose, and can be turned off by hand.

### 3.10. A/B banks

In a board project, only the first instruction memory carries the A/B banks, whatever its type. The **A/B banks** switch in the **Memory** tab comes on; when on, an update writes one bank and keeps the other, and the program must fit in one bank.

1. The minimum size of the first instruction memory is two 4K sectors, one for each bank, and the size is always a multiple of 4K. The app adjusts the value when it does not comply.
2. When the BOOT_MEMORY is smaller than 4K, the first instruction memory starts at 4K, the alignment of the banks.
3. With the switch off, the program uses the whole instruction memory and the boot jumps straight to it.

Targets without a board have no A/B banks.

## 4. Old projects

Projects created by earlier versions, with the `Insper-RISC-V/` folder, still open to check, edit and generate. In them Tools does not derive addresses or interrupts from a change, so adjust by hand what follows from it.

In them the **Software** tab only updates the drivers of a C or Rust application that already exists, with the SDK installed in its own checkout.

## 5. Build the FPGA and program the board

Building the hardware and programming the board requires Quartus on the computer.

1. Install Quartus Prime Lite in `/opt/altera_lite`. For another place or version, set `QUARTUS_ROOT` and `QUARTUS_VERSION` before opening the app; the default version is `25.1std`.
2. In a board project, save or generate the changes and open the **Programs** tab.
3. Click **Build the FPGA**. When it ends, the app shows the logic usage and whether timing closed.
4. To program, connect the board by the USB-Blaster cable and build a program with the **Build** button.
5. Choose the program and click **Program the board**. The app asks first, builds the FPGA with the program embedded and programs it. If someone else is using the board on this computer, it waits its turn.
6. With the board already programmed, **Check on the board** loads the chosen program and checks the result, without building the FPGA.

Programming requires the `dev_tools` image with Tools 1.52.0 or newer.

## 6. Settings

The **Settings** button, in the bar of the start screen, opens two cards. A dot on the gear warns that the base or the image has an update.

| Card | What it shows | Actions |
| :--- | :--- | :--- |
| Base (Platform and modules) | The status, the origin, the folder, the modules and the Platform commits, local and remote | **Origin to download again**, which when empty uses `insper-riscv/Platform` and applies when there is no copy in the base folder; **Download the base** or **Update the base** |
| Tools (dev_tools Docker image) | The status, the image in use, the digest in use and the GitHub (GHCR) one and the creation date | **Download image** or **Update image** |

**Check for updates**, in the bar of the screen itself, queries GitHub and the image again.

## 7. Development

The environment variables that the app and the package read are these.

| Variable | Effect |
| :--- | :--- |
| `PLATFORMAPP_TOOLS_IMAGE` | Uses the given Tools image (`name:tag`), built on the computer, and does not download it |
| `QUARTUS_ROOT` | Quartus folder, default `/opt/altera_lite` |
| `QUARTUS_VERSION` | Quartus version, default `25.1std` |
| `XDG_CACHE_HOME` | Changes the cache folder; the base lives in `$XDG_CACHE_HOME/riscv-tools/base`, and without the variable in `~/.cache/riscv-tools/base` |
| `XDG_DATA_HOME` | Changes the folder where the `install.sh` and `uninstall.sh` of the `tar.gz` put the shortcut and the icon, default `~/.local/share` |
| `XDG_RUNTIME_DIR` | Where the app looks for the rootless Docker socket, when there is no `/var/run/docker.sock` |
| `FLUTTER_LINUX_RENDERER` | When set, the app does not pick software drawing by itself for screens of different scales (section 1.5) |
| `FLUTTER` | Path of the `flutter` used by `tool/build_package.sh` (section 1.2) |

The verification commands, the test variables and the `tool/` scripts are in the [contribution guide](CONTRIBUTING.en.md).

## 8. License

The repository is distributed under the [Apache License, Version 2.0](LICENSE).

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](LICENSE).
