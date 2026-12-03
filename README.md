# PlatformApp

Aplicativo Flutter para Linux que cria e edita plataformas Insper-RISC-V e gera aplicações C ou Rust para o VS Code.

## Criar hardware e software

1. Instale Docker e permita que seu usuário execute containers. Instale também VS Code com a extensão **Dev Containers**.
2. No app, prepare os dados do repositório e a imagem de ferramentas. É necessário acesso à internet na primeira preparação.
3. Em **Novo projeto**, escolha **Somente hardware**, **C** ou **Rust**, além da placa, núcleo, memória e periféricos.
4. Crie o projeto. Para C/Rust, o SDK gera os drivers a partir dos endereços e instâncias do `platform.yaml` efetivamente criado.
5. Abra a pasta principal no VS Code e escolha **Reopen in Container**. O ambiente instala a extensão RV32 incluída no SDK. Em um arquivo `.c` ou `.rs`, ela disponibiliza os comandos de programação e execução na FPGA.

Projetos de hardware existentes têm uma aba **Software**, onde é possível adicionar uma aplicação, atualizar os drivers ou abrir a pasta no VS Code. O app não substitui uma aplicação existente. Preserve todo o projeto ao copiá-lo para outro computador: o SDK é incluído na subpasta `Insper-RISC-V`, sem exigir um SDK registrado globalmente.

```text
meu-projeto/
├── project.yaml                 # projeto de hardware
├── Insper-RISC-V/               # hardware e SDK local
│   └── src/.../platform.yaml    # fonte das escolhas de hardware
├── rv32.toml                    # aplicação vinculada a esse platform.yaml
├── src/main.c ou src/main.rs
├── vendor/                      # drivers e exemplos por periférico
├── .devcontainer/               # ambiente de desenvolvimento
├── .vscode/                     # tarefas e configurações
└── SOFTWARE.md                  # instruções da aplicação
```

A aplicação usa `platform = "project"`, `platform_file` relativo ao checkout incluído e `cpu_profile = "auto"`. Nesse modo, a ISA vem do bloco `core` do YAML; altere o hardware no app. Os exemplos em `vendor/<driver>/example` também são projetos independentes com Dev Container e referência ao mesmo SDK.

## Alterar a plataforma

Edite núcleo, regiões de memória, periféricos ou relógios e salve o YAML. Ao executar **Gerar**, o app primeiro gera o hardware e depois atualiza os drivers, se houver aplicação. **Conferir** só valida o hardware. A aba **Software** também permite atualizar os drivers manualmente. O SDK recusa substituir arquivos gerados que foram editados pelo usuário; os erros aparecem no app.

O `platform.yaml` determina os periféricos e seus endereços. Duas instâncias de GPIO, por exemplo, produzem os respectivos endereços e grupos na interface gerada; não são reduzidas a uma única instância. Rust recebe o runtime `no_std` com allocator C, `alloc`, `print!`/`println!`, entrada de programa e dependências locais dos drivers habilitados.

## Limites atuais

- A aplicação C/Rust requer uma base **RV32I**, com extensões opcionais, uma região de instruções, uma região de dados e as áreas reservadas `stdout`, `tohost` e `fromhost` dentro da RAM. Outras bases e múltiplas regiões continuam disponíveis para projetos somente de hardware.
- Plataformas físicas personalizadas não têm uma simulação completa de SoC/dispositivos no SDK. **Simulate** informa essa limitação; a geração de drivers não adiciona modelos de simulação dos periféricos. Use os fluxos de build e FPGA compatíveis com a placa.
- Compilar hardware e programar a placa requer Quartus e o acesso local/remoto à FPGA configurados no ambiente. A validação desta integração cobre geração e compilação do software, não programação física de todas as placas.

## Desenvolvimento e SDK incluído

Use Flutter **3.50.0** (Dart 3.14), compatível com o lockfile do projeto:

```bash
flutter pub get
flutter analyze
flutter test
flutter build linux --release
```

`assets/sdk-workspace.tar.gz` contém um recorte versionado do SDK, runtime, extensão e drivers C/Rust, sem builds, caches, toolchains ou RTL substituto. O manifesto interno `sdk/SDK-MANIFEST.json` registra a revisão de origem e o SHA-256 de cada arquivo. O SDK valida os hashes antes de instalar o recorte no novo checkout e preserva os arquivos substituídos em `.rv32/sdk-backup-*`. O Tools é fixado por revisão e patch, em vez de depender da versão global do computador.

Para atualizar o pacote a partir de um checkout revisado do SDK, com os submódulos inicializados:

```bash
tool/update_sdk_bundle.sh /caminho/Insper-RISC-V
```

Não é necessário publicar a branch do SDK em `main` para usar o pacote incluído no aplicativo. O projeto de hardware continua sendo criado a partir dos dados que o app preparou da main; o pacote atualiza somente os arquivos do SDK e drivers, preservando o RTL desse checkout.

Os testes e a revisão do SDK usados nesta entrega estão descritos em
[docs/software-validation.md](docs/software-validation.md).
O executável Linux precisa ser distribuído com **toda** a pasta
`build/linux/x64/release/bundle` (incluindo `lib/` e `data/`).

## Licença

O repositório é distribuído sob a [Apache License, Version 2.0](LICENSE). A exceção são os dados de teste de [test/fixtures/base/boards/mkr-vidor-4000](test/fixtures/base/boards/mkr-vidor-4000/README.md), sob a GPL versão 3.
