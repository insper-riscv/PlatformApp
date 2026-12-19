# Criar um projeto

🌐 [Português](create-project.md) · [English](../en/create-project.md)

Os nomes em negrito são os rótulos da tela. O Tools é o `riscv-tools`, que gera, confere e grava os arquivos do projeto. A base é o repositório `insper-riscv/Platform` com os seus quatro módulos.

## 1. Tela inicial

A tela inicial tem dois modos, **Criar projeto** e **Abrir existente**. Para abrir, informe a **Pasta do projeto** (ou use **Escolher**) e clique em **Abrir**.

A pasta em que os projetos novos são criados começa em `~/Insper-Projects`. A última escolhida fica guardada nas preferências.

## 2. As quatro páginas

Use **Próximo** e **Voltar**, ou clique no nome da página.

| Página | O que você escolhe |
| :--- | :--- |
| **Início** | Nome, pasta (**Criar dentro de**), alvo, placa e linguagens |
| **Core** | A base e as extensões do processador |
| **Memória** | Barramento de endereços, memórias e caches |
| **Periféricos** | Os periféricos e os pinos de cada um |

### 2.1. Início

As etiquetas mostram o que a placa tem. Marque as linguagens (C, C++ e Rust) que quer preparar; cada uma ganha a sua pasta em `software/`. Os alvos que aparecem como indisponíveis são os que a versão do Tools não cria.

### 2.2. Core

Um projeto novo começa sem nenhuma extensão marcada. As que a memória ou o barramento exigem ficam ligadas e travadas; veja [as extensões que o app liga sozinho](memory.md).

Abaixo das extensões ficam o perfil e os parâmetros do núcleo, com as opções que o `riscv-tools` da imagem informa.

| Item | O que faz |
| :--- | :--- |
| **Perfil RISC-V** | Declara `RVI20U32`, `MC100-32` ou `MC200-32`, mostra o que falta e **Ligar o que falta** ajusta a base, as extensões e os parâmetros |
| Parâmetros | Escolhem os circuitos de multiplicação e divisão, as entradas de PMP, a depuração e o trace |

Um parâmetro marcado como **Ainda sem hardware** fica desabilitado.

### 2.3. Memória

Ajuste o barramento de endereços, a memória de inicialização (BOOT_MEMORY) e as caches. Para as memórias de instruções e de dados, ajuste o tipo, o endereço e o tamanho.

| Regra | Valor |
| :--- | :--- |
| Tamanho da BOOT_MEMORY | De 512 B a 128 MB, limitado pela memória interna da FPGA |
| Ordem no mapa | BOOT_MEMORY no endereço zero, depois as instruções e depois os dados |

Num projeto de placa novo, os valores iniciais são estes.

| Item | Valor inicial |
| :--- | :--- |
| BOOT_MEMORY | 2K |
| Instruções e dados | **RAM interna do Core**, em blocos de RAM |
| Caches | Desligadas |
| **Bancos A/B** | Ligados |

Com os **Bancos A/B** desligados, o programa usa a memória de instruções inteira e o boot salta direto para ele. A chave precisa do Tools 1.55.0 ou mais novo. Veja os detalhes em [Memória](memory.md).

### 2.4. Periféricos

Acrescente, ajuste ou remova periféricos. Em **Pinos da placa por sinal**, escolha o pino de cada sinal ou deixe o padrão da placa. Confira com **Conferir** e clique em **Criar projeto**. **Cancelar** interrompe a operação em andamento.

Um periférico de grupos (LEDs, chaves, botões, display e GPIO) pode ser acrescentado de novo enquanto houver pino livre. O bloco novo leva os pinos livres e tem o seu próprio endereço.

## 3. O rascunho

Ao sair da primeira página o Tools monta um rascunho do projeto numa pasta provisória `.criando-*`, e as outras páginas editam esse rascunho. **Criar projeto** grava as escolhas, gera o hardware e leva o projeto para a pasta escolhida.

Quando a base local fica para trás, a primeira página avisa e oferece **Atualizar a base**.

Fechar a janela também cancela o que estiver em andamento, e o app encerra o contêiner e apaga a pasta provisória antes de sair. Se o processo for morto à força, faça a limpeza à mão.

1. Apague a pasta `.criando-*` que sobrar na pasta de projetos.
2. Pare o contêiner `platformapp-*` que aparecer em `docker ps`.

## 4. Pastas do projeto

```text
meu-projeto/
├── project.yaml
├── README.md
├── rt                         # riscv-tools com o Quartus do computador
├── software/<c|cpp|rust>/     # uma pasta por linguagem marcada
└── hardware/
    ├── Platform/  Common-Components/  Core/  Memory/  Peripherals/
    ├── src/<família>/<nome>/platform.yaml
    └── tests/                 # programas do projeto (c e asm)
```

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
