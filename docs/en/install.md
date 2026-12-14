# Installation

🌐 [Português](../pt-br/install.md) · [English](install.md)

PlatformApp runs `riscv-tools`, called Tools here, inside the `dev_tools` Docker image. The base is the `insper-riscv/Platform` repository with its four modules.

## 1. Requirements

1. Linux x86_64 with glibc 2.34 or newer and GTK 3.
2. Docker, and your user allowed to run containers (`docker run hello-world` works without `sudo`).
3. Internet access on the first launch, to download the `dev_tools` image and the base.
4. The `dev_tools` image with Tools 1.49.0 or newer.

With an older image the app warns and stops. Features that the image `describe` command does not report stay hidden.

## 2. Build the package

On a machine with Flutter 3.50, in the repository folder:

```bash
tool/build_package.sh
```

The files land in `dist/`: the `tar.gz`, the `.deb` (when `dpkg-deb` is present) and `SHA256SUMS`. To use a Flutter outside the `PATH`, pass `FLUTTER=/path/bin/flutter`.

The package requires a glibc at least as new as the one the executable asks for. Build on a distribution as old as the oldest one it will run on.

## 3. Install the package

Check what you received, in the folder of the files:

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

## 4. First launch

1. Open the app and wait for the `dev_tools` image download, which takes a few minutes.
2. Wait for the base to be ready. It is kept in `~/.cache/riscv-tools/base`.

## 5. Screens with different scales

On Wayland, screens can have different scales (for example 125% on one and 100% on the other). In that case the app draws without the GPU, so that the interface comes out the right size on all of them.

If a screen of another scale is connected while the app is open and the interface looks too large or too small, close and reopen the app.

---

Copyright 2026 Insper. Licensed under the [Apache License, Version 2.0](../../LICENSE).
