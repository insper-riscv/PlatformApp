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

Creation has four pages. Use **Next** and **Back**, or click the page name.

1. **Start:** give a name, choose the folder, the target and the board. The tags show what the board has. Tick the languages (C, C++ and Rust) you want to prepare; each one gets its own folder in `software/`.
2. **Core:** choose the base and the extensions. The board defaults come ticked.
3. **Memory:** adjust the address bus, the boot memory, the type, the address and the size of the ROM and the RAM, and the caches. The boot memory ranges from 512 B to 128 MB, limited by the FPGA internal memory, and always starts at zero, the ROM comes after it and the RAM after the ROM. On a board, the **A/B banks in FLASH** switch comes on; when off, the program uses the whole FLASH and the boot jumps straight to it. The switch needs Tools 1.55.0 or newer.
4. **Peripherals:** add, adjust or remove peripherals (under **Board pins per signal**, choose the pin of each signal or keep the board default), check with **Check** and click **Create project**. **Cancel** stops the operation in progress.

When leaving the first page, Tools assembles a draft of the project in a temporary `.criando-*` folder, and the other pages edit that draft. **Create project** writes the choices, generates the hardware and moves the project to the chosen folder.

When the local base falls behind, the first page warns and offers **Update the base**.

Closing the window also cancels what is in progress: the app stops the container and deletes the temporary folder before exiting. If the process is killed, delete by hand the `.criando-*` folder left in the projects folder and stop the `platformapp-*` container shown by `docker ps`.

The targets shown as unavailable are the ones the Tools version does not create.

```text
my-project/
├── project.yaml
├── rt                         # riscv-tools with the computer's Quartus
└── hardware/
    ├── Platform/  Common-Components/  Core/  Memory/  Peripherals/
    └── src/<family>/<name>/platform.yaml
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

The **Core**, **Memory** and **Peripherals** tabs have the same forms as creation. What they do not cover remains editable in the **All fields** block of each one. Projects in the old format show the Memory through the fields only.

The types on each side, where each one applies and how many fit come from the board `describe` (`memory_support`). With a Tools image that does not report it, the memory type is only displayed.

| Selector group | Type | Note |
| :--- | :--- | :--- |
| Core internal RAM | RAM blocks, inside the Core, no cache | For instructions it works alone or as the first of several; for data, only alone |
| Core internal RAM | LUTs, inside the Core, no cache | Appears when `limits.onchip_storage` and the board `storage` carry `lut`; writes `storage: lut` |
| Memory simulated on the FPGA | RAM blocks or LUTs, on the bus, with the delay of a chip | LUTs hold a few KB and appear when Tools offers them |
| Board chips | NOR FLASH, SDRAM and SRAM | Only the chips the board has |

The LUT memory warnings come from `memory_support.logic` and are only help: what fits in LUTs, that without MLAB the first instruction memory is a ROM and only changes by generating the bitstream again, and that JTAG cannot reach the data RAM in LUTs. Nothing is refused by the app; the Tools `fit` is what checks the fit.

When `limits.boot_storage` carries `lut`, the BOOT_MEMORY card gains the **Keep the BOOT_MEMORY in LUTs** switch, which writes `memory.boot.storage: lut`. In RAM blocks, the default, nothing is written. A base without these fields only offers RAM blocks.

### 3.1. Several memories

The **instruction memory** and **data memory** buttons add memories after the first one, and each can be removed. They require a Platform with `mem_range_decoder`.

1. The first instruction memory sits right after the BOOT_MEMORY. The following ones start where the previous ends, or at the written address. The app warns when a gap is left.
2. The data sits at consecutive addresses (or free ones, see below). The last one holds `stdout`, `tohost`, `fromhost` and the stack.
3. All instructions come before the data. When needed, the app pushes the RAM.
4. Each side has one cache, in the first memory that accepts it. With the first instruction memory inside the Core, the cache goes in the next memory.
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

The **Programs** tab builds the project programs and runs them in Spike. On the simulation and ASIC targets, **Simulate** runs them on the hardware. A project created with a language ticked already brings the `tests/c/ola` program.

### 3.4. ASIC projects

The ASIC target appears in creation when the base offers it and needs Tools 1.51.0 or newer in the `dev_tools` image. An ASIC project has no board and gains the **ASIC** tab, which works on the saved file.

| Action | What it does |
| :--- | :--- |
| Generate ASIC project | Writes the top, the timing constraints, the source list and the macro manifest |
| Check netlist | Synthesizes the project and shows the report |

The report lists the errors, the macros, the black boxes found, the bits without reset and the cells. The check is structural; run the programs in **Simulate** before considering the netlist verified.

### 3.5. C, C++ or Rust application

In a new project, the **Software** tab creates the applications in C, C++ and Rust, each in `software/<c|cpp|rust>`, with the base SDK (`hardware/Platform/sdk`) and the drivers of the platform peripherals. After **Generate**, the drivers are updated.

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

## 4. Old projects

Projects created by earlier versions, with the `Insper-RISC-V/` folder, still open to check, edit and generate. In them Tools does not derive addresses or interrupts from a change, so adjust by hand what follows from it.

In them the **Software** tab only updates the drivers of a C or Rust application that already exists, with the SDK installed in its own checkout.

## 5. Build the FPGA and program the board

Building the hardware and programming the board requires Quartus on the computer.

1. Install Quartus Prime Lite in `/opt/altera_lite`. For another place or version, set `QUARTUS_ROOT` and `QUARTUS_VERSION` before opening the app.
2. In a board project, save or generate the changes and open the **Programs** tab.
3. Click **Build the FPGA**. When it ends, the app shows the logic usage and whether timing closed.
4. To program, connect the board by the USB-Blaster cable and build a program with the **Build** button.
5. Choose the program and click **Program the board**. The app asks first, builds the FPGA with the program embedded and programs it. If someone else is using the board on this computer, it waits its turn.
6. With the board already programmed, **Check on the board** loads the chosen program and checks the result, without building the FPGA.

Programming requires the `dev_tools` image with Tools 1.52.0 or newer.

## 6. Development

To test the app with another Tools image, built on the computer, open it with `PLATFORMAPP_TOOLS_IMAGE=name:tag`. The app uses that image and does not download it.

The verification commands are in the [contribution guide](CONTRIBUTING.en.md).

## 7. License

The repository is distributed under the [Apache License, Version 2.0](LICENSE).

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](LICENSE).
