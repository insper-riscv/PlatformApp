# Memory

🌐 [Português](../pt-br/memory.md) · [English](memory.md)

This document details the **Memory** tab, which is also the **Memory** page of creation. Names in bold are translations of the labels on screen.

| Term | Meaning |
| :--- | :--- |
| Tools | `riscv-tools`, which generates, checks and writes the files |
| Core | The processor of the project |
| BOOT_MEMORY | The boot memory, at address zero |
| Base | The `insper-riscv/Platform` repository with its modules |
| `platform.yaml` | The file that describes the project hardware |

## 1. Memory types

The types on each side, where each one applies and how many fit come from the board `describe` command (`memory_support`). With a Tools image that does not report it, the memory type is only displayed.

| Selector group | Type | Note |
| :--- | :--- | :--- |
| **Core internal RAM** | RAM blocks, inside the Core, no cache | See the places below |
| **Core internal RAM** | LUTs, inside the Core, no cache | Appears when `limits.onchip_storage` and the board `storage` carry `lut`; writes `storage: lut` |
| **Memory simulated on the FPGA** | RAM blocks or LUTs, on the bus, with the delay of a chip | LUTs hold a few KB and appear when Tools offers them |
| **Board chips** | NOR FLASH, SDRAM and SRAM | Only the chips the board has |

The Core internal memory in RAM blocks applies in these places.

| Side | Where it applies |
| :--- | :--- |
| Instructions | Alone or as the first of several |
| Data | Alone or among several, in any position |

### 1.1. Memories in LUTs

The warnings come from `memory_support.logic` and are only help. The app refuses nothing; the Tools `fit` command is what checks the fit. The warnings cover these points.

1. What fits in LUTs.
2. Without MLAB, the first instruction memory is a ROM and only changes by generating the bitstream again.
3. JTAG cannot reach the data memory in LUTs.

When `limits.boot_storage` carries `lut`, the BOOT_MEMORY card gains the **Keep the BOOT_MEMORY in LUTs** switch, which writes `memory.boot.storage: lut`. In RAM blocks, the default, nothing is written. A base without these fields only offers RAM blocks.

When the type changes, the app adjusts the bus, the size and the clock of the external memory. Every size in an external memory shows the chip capacity. Check the size and use **Check**.

### 1.2. Automatic addresses

Every **Start address** field takes `auto`, and the pencil of the field writes it. On saving, Tools picks the address and the file keeps the number. `auto` needs Tools 1.83.0 or newer.

### 1.3. Address width

The **Address width** goes from 1 to the XLEN of the core. The minimum of each project is what its memories and peripherals take, and **Check** warns when they do not fit.

## 2. Several memories

The **instruction memory** and **data memory** buttons add memories after the first one, and each can be removed. They require a base whose Memory module has the address range decoder.

### 2.1. Order in the map

1. The first instruction memory sits right after the BOOT_MEMORY.
2. Each following one starts where the previous ends, or at the written address.
3. All instructions come before the data. When needed, the app pushes the data memory.
4. The data sits at consecutive addresses, or free ones (section 2.3).
5. The data memory at the highest address holds `stdout`, `tohost`, `fromhost` and the stack.

When the first instruction memory is inside the Core, the second starts at the end of a power-of-two window. That window covers the BOOT_MEMORY and the first memory. The app warns when a gap is left.

### 2.2. Caches

Each side has one cache, in the first memory that accepts it. With the first instruction memory inside the Core, the cache goes in the next memory. The initial size comes from the base (4096 bits on the FPGA target).

A memory that is not written with the board already on carries that warning in the app. So does the data memory in LUTs, because JTAG cannot reach it.

### 2.3. Data memories at free addresses

When `limits.data_free_base` is true, the data memories are free like the instruction ones. Each gets the **Start address** field, in any order of the list.

| Empty field in | Where the memory starts |
| :--- | :--- |
| First data memory | At `0x40000000`, or at the next MiB after the instructions |
| Other data memories | At the end of the previous one |

The only address rule of the app is BOOT_MEMORY at zero, the first instruction memory right after it and the others free. Tools refuses overlap and a start address that is not a multiple of 1 KiB. The `fit` and `check` commands give the physical limits.

1. What lies between two data memories is a hole, which reads zero and discards writes without an access fault.
2. The app shows the hole between the memories and in the address map on the side, with the start and end of each memory.
3. The roles (`resolved.data_roles`) appear on each memory.
4. The memories outside the chain attached to the program appear in `.specs` and in `rv32_platform.h` as `__data<n>` and `RV32_DATA<n>_BASE`.

The program uses these symbols to reach the memories outside the chain, for example `extern char __data0[];`.

| Role | Memory that gets it |
| :--- | :--- |
| `stdout`, `tohost`, `fromhost` and stack | The one at the highest address |
| Cache | The first that is not `onchip` |
| Instruction fetch (`fetch`) | The one that turns it on |

With the file saved, the map comes from `resolved.holes` and `resolved.memories` of the `platform show` command. With pending changes, the app computes it from what is on screen.

Without the `data_free_base` limit, the app keeps the data contiguous, with the start address only on the first.

### 2.4. Large programs

A large program, such as DOOM, uses the first instruction memory inside the Core, the second in the SDRAM and the data in the same SDRAM.

## 3. Split chip

With instructions and data in the same chip (SDRAM or SRAM), the **Split** block appears. The data sits at the start of the chip and the instructions at the top. Change the size of one side and the other gets the rest.

On the instruction side, the beginning that matches what comes before it in the map, such as the BOOT_MEMORY, stays unused. On a 64 MB chip, 4M of instructions and 60M of data give a program of 4M minus the BOOT_MEMORY.

## 4. A/B banks

In a board project, only the first instruction memory carries the A/B banks, whatever its type. The **A/B banks** switch comes on. When on, an update writes one bank and keeps the other, and the program must fit in one bank.

1. The minimum size of the first instruction memory is two sectors, one for each bank.
2. The size is always a multiple of the sector, and the app adjusts the value when it does not comply.
3. When the BOOT_MEMORY is smaller than 4K, the first instruction memory starts at 4K.
4. With the switch off, the program uses the whole instruction memory and the boot jumps straight to it.

The sector depends on the first instruction memory.

| Memory | Sector |
| :--- | :--- |
| FLASH NOR | 4K |
| With `sector_bytes` in the file | The written value |
| Core internal RAM, simulated, SDRAM or SRAM | 1K, with Tools 1.83.0 or newer (4K before it) |

The switch needs Tools 1.55.0 or newer. Targets without a board have no A/B banks.

## 5. Extensions the app turns on by itself

Tools refuses a platform that needs an extension and does not have it. So the app turns the extension on as soon as a memory or bus choice requires it.

| Extension | What it does | The app turns it on when |
| :--- | :--- | :--- |
| Zifencei | Provides the `fence.i` instruction, which synchronizes instruction fetch | Fetch can read a memory that changes (section 5.1) |
| AccessFaults, with Zicsr | Raises an access fault outside the map | The address bus has fewer bits than the core XLEN |

XLEN is the width of the processor registers. Zicsr brings the control and status registers the access fault uses.

### 5.1. When Zifencei is turned on

One of these conditions is enough.

1. There is an instruction cache.
2. There is an instruction memory on the bus.
3. There is a data memory that instruction fetch reaches (`fetch`).

A data-only cache does not count. Fetch can hold a copy of the code older than the one the BOOT_MEMORY wrote, and only `fence.i` makes it see the new one.

### 5.2. How it appears on screen

In the **Core** tab (and in the **Core** page of creation), each extension turned on this way appears ticked and locked, with the reason. The app never turns an extension off. When the reason goes away, it stays ticked but loose, and can be turned off by hand.

Whenever a choice, on any page, turns another extension on or off, a pop-up says what changed and why (for example, `M` turns on `Zmmul`, which it already includes; a narrow `addr_t` turns on `AccessFaults` and `Zicsr`; a CLINT or PLIC entering the map turns on `Zicsr`, `Interrupts` and `AccessFaults`). The pop-up only informs; the extension follows the rules above.

### 5.3. Rules table: which choice locks what

Each row is a rule of the Tools. The **Locks** column says what stays on and locked while the choice exists; the extensions listed only under **Needs** come along, also locked.

| Choice | Locks | Needs | Tools rule |
| :--- | :--- | :--- | :--- |
| `M` | `Zmmul` (included) | | M implies Zmmul |
| `Zicntr` or `Zihpm` | `Zicsr` (included) | | Counters require Zicsr |
| `Interrupts` | `Zicsr` | | Interrupts require Zicsr |
| `AccessFaults` | `Zicsr` | | Access faults require Zicsr |
| `Sscofpmf` | `Zihpm`, `Interrupts` | `Zicsr` | Sscofpmf requires Zihpm and interrupts |
| `addr_t` below XLEN | `AccessFaults` | `Zicsr` | V-A5 |
| Instruction cache | `Zifencei` | | V-I2 |
| Instruction memory on the bus | `Zifencei` | | V-I2 |
| RAM that fetch reaches (`fetch`) | `Zifencei` | | V-I2 |
| CLINT or PLIC in the map | `Interrupts`, `AccessFaults` | `Zicsr` | The Tools turns them on and the screen says they require Interrupts |

Two notes. `Interrupts` and `AccessFaults` because of the CLINT or PLIC are locked only after the app turns them on; a project that already had the CLINT without them is not changed. And the cache is offered only on a memory on the bus, so rules V-C1 and V-C2 (cache without a bus) never show up as a pop-up.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
