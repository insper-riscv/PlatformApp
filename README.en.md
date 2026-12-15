# PlatformApp

🌐 [Português](README.md) · [English](README.en.md)

PlatformApp is a Linux desktop application that creates and edits Insper-RISC-V projects.

You choose the processor, the memories and the peripherals on screen. `riscv-tools`, which the app runs in the `dev_tools` Docker image, generates, checks and writes the files.

The interface is in Portuguese. Names in bold are translations of the labels on screen.

## 1. What is in it

### 1.1. Screens

| Screen | What it is for |
| :--- | :--- |
| **Create project** | Assembles a new project in four pages |
| **Open existing** | Opens an existing project in the editor |
| **Settings** | Updates the hardware modules and the `dev_tools` image |

### 1.2. Editor tabs

| Group | Tab | What it does |
| :--- | :--- | :--- |
| Configure | **Core** | Chooses the base and the processor extensions |
| Configure | **Memory** | Adjusts the instruction and data memories and the caches |
| Configure | **Peripherals** | Adds peripherals and chooses the pins |
| Configure | **Others** | Adjusts clocks, interrupts, video and the remaining hardware fields |
| View | **Overview** | Summarizes the project, the memory map and the pins |
| View | **Diagram** | Draws the system and the processor |
| Use | **Programs** | Builds and simulates programs, and programs the board |
| Use | **Software** | Creates C, C++ and Rust applications |
| Use | **ASIC** | Generates and checks the netlist, in ASIC projects |

### 1.3. Repository folders

| Folder | Content |
| :--- | :--- |
| `lib/` | The application code, in Flutter |
| `test/` | The tests and the recorded `riscv-tools` responses |
| `tool/` | The scripts that generate the package and the test responses |
| `linux/` | The Flutter Linux project and the installers |
| `docs/` | The documentation in Portuguese and English |

## 2. Use and test

### 2.1. Requirements

| Item | Needed to |
| :--- | :--- |
| Linux x86_64 with glibc 2.34 or newer and GTK 3 | Run the app |
| Docker without `sudo` | Run `riscv-tools` |
| Flutter 3.50 | Build the package and test |
| Quartus Prime Lite | Build the FPGA and program the board |

The first launch needs internet access and takes a few minutes to download what is missing.

### 2.2. Install

In the repository folder, build the package, install the `.deb` and open the app.

```bash
tool/build_package.sh
sudo apt install ./dist/platformapp_*_amd64.deb
platformapp
```

The [installation guide](docs/en/install.md) also shows the `tar.gz` package, which does not use `sudo`.

### 2.3. Test

```bash
flutter pub get
flutter test
```

## 3. Where to start

| I want to | Read |
| :--- | :--- |
| Create the first project | [Create a project](docs/en/create-project.md) |
| Choose the memories | [Memory](docs/en/memory.md) |
| Run a program on the board | [Programs and board](docs/en/programs-and-board.md) |
| Contribute code | [Contribution guide](CONTRIBUTING.en.md) |
| See every document | [Index](docs/en/README.md) |

## 4. License

The repository is distributed under the [Apache License, Version 2.0](LICENSE).

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](LICENSE).
