# PlatformApp

🌐 [Português](README.md) · [English](README.en.md)

O PlatformApp é um aplicativo de desktop para Linux que cria e edita projetos Insper-RISC-V.

Você escolhe o processador, as memórias e os periféricos na tela. O `riscv-tools`, que o app roda na imagem Docker `dev_tools`, gera, confere e grava os arquivos.

A interface está em português. Os nomes em negrito são os rótulos da tela.

## 1. O que há nele

### 1.1. Telas

| Tela | Para que serve |
| :--- | :--- |
| **Criar projeto** | Monta um projeto novo em quatro páginas |
| **Abrir existente** | Abre no editor um projeto que já existe |
| **Configurações** | Atualiza os módulos de hardware e a imagem `dev_tools` |

### 1.2. Abas do editor

| Grupo | Aba | O que faz |
| :--- | :--- | :--- |
| Configurar | **Núcleo** | Escolhe a base e as extensões do processador |
| Configurar | **Memória** | Ajusta as memórias de instruções e de dados e as caches |
| Configurar | **Periféricos** | Acrescenta periféricos e escolhe os pinos |
| Configurar | **Outros** | Ajusta relógios, interrupções, vídeo e os demais campos do hardware |
| Ver | **Visão geral** | Resume o projeto, o mapa de memória e os pinos |
| Ver | **Diagrama** | Desenha o sistema e o processador |
| Usar | **Programas** | Compila e simula programas, e grava a placa |
| Usar | **Software** | Cria aplicações em C, C++ e Rust |
| Usar | **ASIC** | Gera e confere a netlist, nos projetos ASIC |

### 1.3. Pastas do repositório

| Pasta | Conteúdo |
| :--- | :--- |
| `lib/` | O código do aplicativo, em Flutter |
| `test/` | Os testes e as respostas gravadas do `riscv-tools` |
| `tool/` | Os scripts que geram o pacote e as respostas de teste |
| `linux/` | O projeto Linux do Flutter e os instaladores |
| `docs/` | A documentação em português e em inglês |

## 2. Usar e testar

### 2.1. Requisitos

| Item | Necessário para |
| :--- | :--- |
| Linux x86_64 com glibc 2.34 ou mais nova e GTK 3 | Rodar o app |
| Docker sem `sudo` | Rodar o `riscv-tools` |
| Flutter 3.50 | Gerar o pacote e testar |
| Quartus Prime Lite | Compilar a FPGA e gravar a placa |

A primeira abertura precisa de internet e leva alguns minutos para baixar o que falta.

### 2.2. Instalar

Na pasta do repositório, gere o pacote, instale o `.deb` e abra o app.

```bash
tool/build_package.sh
sudo apt install ./dist/platformapp_*_amd64.deb
platformapp
```

A [instalação](docs/pt-br/install.md) mostra também o pacote `tar.gz`, que não usa `sudo`.

### 2.3. Testar

```bash
flutter pub get
flutter test
```

## 3. Por onde começar

| Quero | Leia |
| :--- | :--- |
| Criar o primeiro projeto | [Criar um projeto](docs/pt-br/create-project.md) |
| Escolher as memórias | [Memória](docs/pt-br/memory.md) |
| Rodar um programa na placa | [Programas e placa](docs/pt-br/programs-and-board.md) |
| Contribuir com o código | [Guia de contribuição](CONTRIBUTING.md) |
| Ver todos os documentos | [Índice](docs/pt-br/README.md) |

## 4. Licença

O repositório é distribuído sob a [Apache License, Version 2.0](LICENSE).

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](LICENSE).
