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
