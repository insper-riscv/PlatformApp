# Como contribuir

🌐 [Português](CONTRIBUTING.md) · [English](CONTRIBUTING.en.md)

Este documento reúne as regras que são só do PlatformApp. As regras de código por linguagem são as dos guias da organização.

## 1. Guias da Organização

Os guias ficam em [`insper-riscv/.github`](https://github.com/insper-riscv/.github/tree/main/contributing), na pasta `contributing/`, e valem para todo arquivo do repositório.

| Linguagem | Guia | Onde vale aqui |
| :--- | :--- | :--- |
| Dart | [dart.md](https://github.com/insper-riscv/.github/blob/main/contributing/pt-br/dart.md) | `lib/` e `test/` |
| Flutter | [flutter.md](https://github.com/insper-riscv/.github/blob/main/contributing/pt-br/flutter.md) | O aplicativo inteiro, com o `analysis_options.yaml` |
| Markdown | [markdown.md](https://github.com/insper-riscv/.github/blob/main/contributing/pt-br/markdown.md) | `README`, `CONTRIBUTING` e todo outro `.md` |
| Bash | [bash.md](https://github.com/insper-riscv/.github/blob/main/contributing/pt-br/bash.md) | `tool/*.sh` e `linux/packaging/*.sh` |

## 2. Ambiente

Linux com Flutter **3.50** (Dart 3.14). Para usar o app, e não só para desenvolvê-lo, também é preciso Docker.

## 3. Antes de abrir um PR

```bash
flutter pub get
dart format -o none --set-exit-if-changed .
dart analyze --fatal-infos
flutter test
flutter build linux --release
```

Os cinco comandos precisam terminar sem erro. O workflow `ci` roda, em todo Pull Request e na imagem `ci-flutter` da Infra, o `dart format -o none --set-exit-if-changed .`, o `flutter analyze`, o `dart analyze --fatal-infos`, os testes e o pacote, e guarda os pacotes gerados. O PR só passa com a formatação e a análise sem achados, avisos informativos incluídos.

O CI roda os jobs abaixo em todo Pull Request.

| Job | O que confere |
| :--- | :--- |
| `Dart: Check` | Os comandos acima e o pacote Linux, na imagem `ci-flutter` |
| `Repository: Guides` | Os guias de Markdown e de Bash, por `riscv-tools --root . check-guides --lang markdown,bash` na imagem `ci-elf`, e o `riscv-tools check-names` |

O `analysis_options.yaml` segue a referência de Flutter da organização, com os modos estritos do analisador ligados e a largura de linha de 80 colunas.

A versão do `pubspec.yaml` sobe em todo PR que muda o app.

## 4. Testes

Um teste não lê arquivos de fora do repositório, e um dado ausente faz o teste falhar. Um teste que depende de um serviço ausente na máquina é marcado como pulado.

As respostas do Tools usadas nos testes ficam em `test/fixtures/api/` e são geradas pelo Tools de verdade, nunca escritas à mão.

```bash
tool/generate_fixtures.sh /caminho/Tools
```

O gerador aceita um segundo argumento opcional, um checkout antigo do Insper-RISC-V no commit `c7349697`, que grava o `legacy_show.json`. O caso lê `src/cyclone-v/de0-cv/platform.yaml`, que só existe nesse checkout antigo. O arquivo versionado é a resposta do Tools 1.49.0, e o Tools 2.10.0 recusa esse projeto, de modo que passar o argumento com ele troca a resposta por um erro. Sem o argumento, o arquivo fica como está.

O gerador usa o `origin/main` do Tools e a Platform publicada; para um Tools ou uma Platform ainda não publicados, defina `TOOLS_REF=<commit>` e `PLATFORM_SOURCE=<clone da Platform>`.

As respostas do alvo ASIC (`asic_*.json`) saem de outro script, que vale o commit em `HEAD` de cada repositório. A `Memory` e os `Peripherals` são opcionais e se sobrepõem aos módulos que a `Platform` fixa.

```bash
tool/generate_asic_fixtures.sh /caminho/Tools /caminho/Platform /caminho/Memory /caminho/Peripherals
```

As respostas do `build-libs` (`libs_*`) saem de um script próprio, que usa o `origin/main` do Tools e um `libs-build` falso (`tool/fake_libs_build.sh`). Para um Tools ainda não publicado, defina `TOOLS_REF=<commit>`.

```bash
tool/generate_libs_fixtures.sh /caminho/Tools
```

Os testes de ponta a ponta criam projetos com o Docker e a rede. O `e2e_scenarios_test.dart` aplica, gera e confere os projetos que as páginas montam, e leva dezenas de minutos.

```bash
PAPP_E2E=1 flutter test test/e2e_test.dart test/e2e_scenarios_test.dart
```

Para um Tools ou uma Platform ainda não publicados, use `PLATFORMAPP_TOOLS_IMAGE=nome:etiqueta` e `PAPP_E2E_BASE=/caminho/Platform`. Os testes de ponta a ponta leem estas variáveis.

| Variável | Efeito |
| :--- | :--- |
| `PAPP_E2E` | Com `1`, liga os testes de ponta a ponta; sem ela eles ficam pulados |
| `PAPP_E2E_BASE` | A origem da base (pasta ou remoto), no lugar da `Platform` publicada |
| `PAPP_E2E_BASE_FOLDER` | Uma base já copiada, a pasta `base`, usada pelos testes do Zifencei e dos dados livres |
| `PAPP_E2E_KEEP` | Uma pasta onde os projetos dos cenários ficam guardados, para olhar depois |
| `PAPP_E2E_VENV` | O ambiente Python de um Tools, montado no contêiner no lugar do que a imagem traz |
| `PAPP_E2E_TOOLS` | O código desse Tools, montado no contêiner junto com o ambiente |
| `PAPP_E2E_PYTHON` | Uma pasta do Python, montada no contêiner junto com o ambiente |
| `PAPP_E2E_PATH` | O `PATH` que vem depois do ambiente, padrão `/usr/local/bin:/usr/bin:/bin` |

O app não repete regra de plataforma em Dart. O que depende de placa, alvo ou perfil vem do `describe`, e quem confere é o Tools.

## 5. Pacote

O `tool/build_package.sh` compila o app e escreve em `dist/` o `tar.gz`, o `.deb` (quando há o `dpkg-deb`) e o `SHA256SUMS`, para a arquitetura da máquina em que roda.

| Arquitetura da máquina | Nome do `tar.gz` | `.deb` |
| :--- | :--- | :--- |
| x86_64 | `platformapp-<versão>-linux-x64.tar.gz` | `platformapp_<versão>_amd64.deb` |
| aarch64 | `platformapp-<versão>-linux-arm64.tar.gz` | `platformapp_<versão>_arm64.deb` |

Outra arquitetura termina com erro. Os scripts `linux/packaging/install.sh` e `uninstall.sh` entram no `tar.gz`, e o `.desktop` e o ícone, nos dois formatos.

## 6. Pull Requests

1. Um assunto por PR, sempre para a `main`.
2. A descrição diz o que muda, o que foi verificado e o que não foi.
3. Commits assinados.

## 7. Licença

As contribuições são distribuídas sob a Apache 2.0, a licença do arquivo `LICENSE`.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](LICENSE).
