# Configurações

🌐 [Português](settings.md) · [English](../en/settings.md)

Os nomes em negrito são os rótulos da tela. A base é o repositório `insper-riscv/Platform` com os seus módulos. O Tools é o `riscv-tools`, que vem na imagem Docker `dev_tools`.

## 1. Tela de configurações

O botão **Configurações**, na barra da tela inicial, abre dois cartões. Um ponto na engrenagem avisa que a base ou a imagem tem atualização.

| Cartão | O que mostra | Ações |
| :--- | :--- | :--- |
| Base (Platform e módulos) | Situação, origem, pasta, módulos e commits da Platform, local e remoto | **Origem para baixar de novo**, **Baixar a base** ou **Atualizar a base** |
| Tools (imagem Docker dev_tools) | Situação, imagem e digest em uso, digest do GitHub (GHCR) e data de criação | **Baixar imagem** ou **Atualizar imagem** |

A **Origem para baixar de novo** vale quando não há cópia na pasta da base. Vazia, ela usa `insper-riscv/Platform`.

**Verificar atualizações**, na barra da própria tela, consulta de novo o GitHub e a imagem.

## 2. Variáveis de ambiente

O app e o pacote leem estas variáveis.

| Variável | Efeito |
| :--- | :--- |
| `PLATFORMAPP_TOOLS_IMAGE` | Usa a imagem indicada (`nome:etiqueta`), montada no computador, sem baixá-la |
| `QUARTUS_ROOT` | Pasta do Quartus, padrão `/opt/altera_lite` |
| `QUARTUS_VERSION` | Versão do Quartus, padrão `25.1std` |
| `XDG_CACHE_HOME` | Pasta do cache, padrão `~/.cache`; a base fica em `riscv-tools/base` dentro dela |
| `XDG_DATA_HOME` | Pasta em que o `install.sh` e o `uninstall.sh` põem o atalho e o ícone, padrão `~/.local/share` |
| `XDG_RUNTIME_DIR` | Onde o app procura o socket do Docker sem root, quando não há `/var/run/docker.sock` |
| `FLUTTER_LINUX_RENDERER` | Quando definida, o app não escolhe o desenho por software das [telas de escalas diferentes](install.md) |
| `FLUTTER` | Caminho do `flutter` usado pelo `tool/build_package.sh` |

As variáveis dos testes estão no [guia de contribuição](../../CONTRIBUTING.md).

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
