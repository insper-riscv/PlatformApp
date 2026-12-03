# PlatformApp

Aplicativo Flutter para Linux que cria e edita projetos Insper-RISC-V. As escolhas são do usuário; quem gera, confere e grava os arquivos é o `riscv-tools`, que o app roda na imagem Docker `dev_tools`.

## 1. Requisitos

1. Linux com Docker, e o seu usuário com permissão para rodar contêineres.
2. Acesso à internet na primeira abertura, para baixar a imagem `dev_tools` e a base.
3. A imagem `dev_tools` com o Tools 1.49.0 ou mais novo. Com uma imagem mais antiga o app avisa e não segue.

## 2. Criar um projeto

1. Abra o app e espere a base ficar pronta. A base é a `insper-riscv/Platform` com os quatro módulos, guardada em `~/.cache/riscv-tools/base`.
2. Dê um nome, escolha a pasta, o alvo e a placa.
3. Ajuste o que quiser no núcleo, na memória, nos periféricos e no console. O que ficar em branco usa o padrão da base.
4. Clique em **Criar projeto**. A saída aparece enquanto o Tools trabalha, e **Cancelar** interrompe a criação.

Os alvos que aparecem como indisponíveis são os que a versão do Tools ainda não cria.

```text
meu-projeto/
├── project.yaml
├── rt                         # riscv-tools com o Quartus do computador
└── hardware/
    ├── Platform/  Common-Components/  Core/  Memory/  Peripherals/
    └── src/<família>/<nome>/platform.yaml
```

## 3. Editar

| Ação | O que faz |
| :--- | :--- |
| Conferir | Valida a plataforma, ou as alterações pendentes, sem gravar |
| Salvar | Grava as alterações, mantendo os comentários do arquivo |
| Gerar | Grava e gera o hardware |
| Descartar | Volta ao que está no arquivo |
| Reler | Lê o arquivo de novo |

Se o Tools encontra um erro, nada é gravado e os achados aparecem na parte de baixo da tela.

A aba **Programas** compila os programas em C do projeto e os roda no Spike. Nos alvos de simulação e ASIC, **Simular** os roda no hardware.

### 3.1 Projetos ASIC

O alvo ASIC aparece na criação quando a base o oferece e precisa do Tools 1.51.0 ou mais novo na imagem `dev_tools`. Um projeto ASIC não tem placa e ganha a aba **ASIC**, que trabalha sobre o arquivo salvo.

| Ação | O que faz |
| :--- | :--- |
| Gerar projeto ASIC | Escreve o topo, as restrições de tempo, a lista de fontes e o manifesto de macros |
| Conferir netlist | Sintetiza o projeto e mostra o relatório |

O relatório traz os erros, as macros, as caixas-pretas encontradas, os bits sem reset e as células. A conferência é estrutural; rode os programas em **Simular** antes de considerar a netlist verificada.

## 4. Projetos antigos

Projetos criados por versões anteriores, com a pasta `Insper-RISC-V/`, continuam abrindo para conferir, editar e gerar. Neles o Tools não deriva endereços nem interrupções a partir de uma alteração, então ajuste o que decorrer dela à mão.

A aplicação C/Rust para o VS Code (aba **Software**) vale só nesses projetos antigos. Abra a pasta principal no VS Code e escolha **Reopen in Container**. A aplicação requer uma base RV32I, uma região de instruções, uma de dados e as áreas reservadas `stdout`, `tohost` e `fromhost` dentro da RAM.

## 5. Gravar a placa

Compilar o hardware e programar a placa requer o Quartus no computador. Use `./rt project help` na pasta do projeto.

## 6. Desenvolvimento

Os comandos de verificação estão no [guia de contribuição](CONTRIBUTING.md). O executável Linux precisa ser distribuído com **toda** a pasta `build/linux/x64/release/bundle`.

O `assets/sdk-workspace.tar.gz` é o SDK C/Rust embutido. Para atualizá-lo a partir de um checkout revisado do Insper-RISC-V, com os submódulos inicializados:

```bash
tool/update_sdk_bundle.sh /caminho/Insper-RISC-V
```

## 7. Licença

O repositório é distribuído sob a [Apache License, Version 2.0](LICENSE).
