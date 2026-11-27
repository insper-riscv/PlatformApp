# Main integration validation — 27 November 2026

The bundled SDK was refreshed from reviewed Insper-RISC-V commit
`40f66b67008910d6ffa3c1069e20dccaae9c6b76` on
`fix/de0-cv-sdk-loading-20261126`, including VSCode extension 0.10.2, current
Tools/Core integration, and the example project configuration ownership fix.
The hardware editor remained based on PlatformApp main `2796f2e`.

- Flutter analysis reported no issues and all 150 tests passed.
- A fresh Linux release build passed in the current tooling container.
- Every archived SDK file hash was verified against its manifest.
- The SDK passed 118 unit tests. A separate clean processor main checkout
  (`2e98cb7e`) passed C/Rust hardware project export, two GPIO instances,
  cross-compilation, relocation/rebuild and generated GPIO child-example builds.
- Twenty generated C/Rust example setups across RV32I and RV32IM/IRQ passed
  repeated parent driver refresh without losing editor or Cargo configuration.
- Separate SDK DE0-CV examples passed physical C full programming with SOF cache
  reuse, Rust fast update, timer checks and non-driving GPIO register checks.
  These tests did not program Flutter-generated hardware or establish motor
  movement; motor activation remained disabled pending wiring identification.

All local test containers were limited to 8 GiB RAM, no extra swap, and two CPUs.
The extension, Tools, Peripherals and SDK were published in review branches;
no main merge was performed. See Insper-RISC-V #182 for current integration CI.

---

# C/Rust integration validation — 23 November 2026

The application reused the existing hardware editor and added a language choice
and software export. The SDK integration was based on Insper-RISC-V main
`20e71cca`, with the export work published at
`cae0f7f6b4b18741bfca94147c1b69ea51d21566` on
`feat/platformapp-workspaces`. This app branch also retained the `dev_tools`
image change from PlatformApp main `2796f2e`.

## Checks performed

- `flutter analyze`: no issues.
- `flutter test --concurrency=2 --reporter expanded`: all 150 tests passed.
  Widget tests covered new-project language selection, adding Rust to an
  existing hardware project, updating drivers after Generate but not Check,
  and displaying refresh failures. Runner tests covered separate path arguments,
  temporary archive cleanup, embedded SDK commands and supported ABIs.
- `flutter build linux --release`: passed with Flutter 3.50.0 / Dart 3.14,
  CMake 3.31.10 and Ninja 1.13.2.
- SDK: 85 unit tests, Ruff lint and format checks passed against current main.
- Opt-in real SDK integration: created DE2-115 hardware projects, added two GPIO
  instances at `0x80001000` and `0x80002000`, generated C and Rust applications,
  cross-compiled both, moved both directories and rebuilt, and compiled each
  generated GPIO child example. Drivers not enabled by the core were filtered.
- All 458 file hashes in the embedded archive matched the SDK archive used for
  the integration test. The manifest recorded the final SDK revision above.

The real integration ran in an isolated container without host mounts, limited
to 8 GiB RAM, no extra swap and two CPUs. Rust 1.85.1 cross-compiled the examples;
GCC and libclang came from the existing SDK test image. No FPGA was accessed.

## Reproduce

Run Flutter checks from the application root. To regenerate the embedded SDK:

```bash
tool/update_sdk_bundle.sh /path/to/reviewed/Insper-RISC-V
flutter analyze
flutter test --concurrency=2
flutter build linux --release
```

The SDK's `.sdk/PLATFORMAPP.md` documented the TOML fields, the opt-in integration
command, dependencies and current limitations. New SDK archives must be built
from a clean, reviewed revision with initialized submodules.

These checks verified software generation and cross-compilation. They did not
verify Quartus synthesis or every board's electrical operation. Custom physical
platforms still lack a complete SDK SoC simulation; the app documents that
limit rather than switching to a different platform silently.
