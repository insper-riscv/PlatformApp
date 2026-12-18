# Programs and board

🌐 [Português](../pt-br/programs-and-board.md) · [English](programs-and-board.md)

Names in bold are translations of the labels on screen. Tools is `riscv-tools`, which the app runs in the `dev_tools` Docker image. The base is the `insper-riscv/Platform` repository with its modules.

## 1. Project programs

The **Programs** tab works on the programs in `tests/c` and `tests/asm`. A project created with a language ticked already brings the `tests/c/ola` program.

| Action | What it does | Where it appears |
| :--- | :--- | :--- |
| **Build** | Builds the project programs | Every project |
| **Run in Spike** | Runs the programs in the Spike instruction simulator | Every project |
| **Simulate (GHDL/cocotb)** | Runs the programs on the simulated hardware | Simulation and ASIC targets |

## 2. C, C++ and Rust applications

In a new project, the **Software** tab creates the applications in `software/<c|cpp|rust>`, with the base SDK (`hardware/Platform/sdk`) and the drivers of the platform peripherals. After **Generate**, the drivers are updated; **Update drivers** updates them at any time.

1. In the language you want, click **Create in C**, **Create in C++** or **Create in Rust**. The ones ticked at project creation are already created.
2. Click **Open in VS Code** and choose **Reopen in Container**.
3. Use the `RV32:` tasks. The guide is in `hardware/Platform/sdk/README.md`, inside the project.

The application requires an RV32I core, instruction memory, data memory and the reserved areas `stdout`, `tohost` and `fromhost`.

The `dev_tools` image carries the C and C++ libraries (libc, libm, libstdc++ and libsupc++) of the most used extension combinations. In a project with an application, the app checks the ones of the core when it creates the project, when it creates an application and on **Save** or **Generate**. When they are missing, it generates them in `hardware/build/libs`, with a progress bar and the **Cancel** button. The first generation takes about 2 minutes, and the following ones reuse the files of the folder. The bar follows the estimated time, because the generator does not report how much is left. A failure keeps the project saved and shows the cause, and the app tries again on the next **Save** or **Generate**.

## 3. Video

On the VGA video card, **Video mode** lists the board modes. The PLL is the FPGA circuit that generates the clocks. Not every mode has a pixel clock that the PLL can make from the project clocks, and Tools refuses the ones that do not.

## 4. Build the FPGA and program the board

Building the hardware and programming the board requires Quartus on the computer.

1. Install Quartus Prime Lite in `/opt/altera_lite`. For another place or version, see the [environment variables](settings.md).
2. In a board project, save or generate the changes and open the **Programs** tab.
3. Click **Build the FPGA**. When it ends, the app shows the logic usage and whether timing closed.
4. Connect the board by the USB-Blaster cable and build a program with the **Build** button.
5. Choose the program and click **Program the board**. The app asks first, builds the FPGA with the program embedded and programs it.
6. With the board already programmed, **Check on the board** loads the chosen program and checks the result, without building the FPGA.

If someone else is using the board on this computer, programming waits its turn. Programming requires the `dev_tools` image with Tools 1.52.0 or newer.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
