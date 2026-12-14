# Settings

🌐 [Português](../pt-br/settings.md) · [English](settings.md)

Names in bold are translations of the labels on screen. The base is the `insper-riscv/Platform` repository with its modules. Tools is `riscv-tools`, which comes in the `dev_tools` Docker image.

## 1. Settings screen

The **Settings** button, in the bar of the start screen, opens two cards. A dot on the gear warns that the base or the image has an update.

| Card | What it shows | Actions |
| :--- | :--- | :--- |
| Base (Platform and modules) | Status, origin, folder, modules and Platform commits, local and remote | **Origin to download again**, **Download the base** or **Update the base** |
| Tools (dev_tools Docker image) | Status, image and digest in use, GitHub (GHCR) digest and creation date | **Download image** or **Update image** |

**Origin to download again** applies when there is no copy in the base folder. When empty, it uses `insper-riscv/Platform`.

**Check for updates**, in the bar of the screen itself, queries GitHub and the image again.

## 2. Environment variables

The app and the package read these variables.

| Variable | Effect |
| :--- | :--- |
| `PLATFORMAPP_TOOLS_IMAGE` | Uses the given image (`name:tag`), built on the computer, without downloading it |
| `QUARTUS_ROOT` | Quartus folder, default `/opt/altera_lite` |
| `QUARTUS_VERSION` | Quartus version, default `25.1std` |
| `XDG_CACHE_HOME` | Cache folder, default `~/.cache`; the base lives in `riscv-tools/base` inside it |
| `XDG_DATA_HOME` | Folder where `install.sh` and `uninstall.sh` put the shortcut and the icon, default `~/.local/share` |
| `XDG_RUNTIME_DIR` | Where the app looks for the rootless Docker socket, when there is no `/var/run/docker.sock` |
| `FLUTTER_LINUX_RENDERER` | When set, the app does not pick software drawing for [screens of different scales](install.md) |
| `FLUTTER` | Path of the `flutter` used by `tool/build_package.sh` |

The test variables are in the [contribution guide](../../CONTRIBUTING.en.md).

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
