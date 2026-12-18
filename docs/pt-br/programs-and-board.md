# Programas e placa

🌐 [Português](programs-and-board.md) · [English](../en/programs-and-board.md)

Os nomes em negrito são os rótulos da tela. O Tools é o `riscv-tools`, que o app roda na imagem Docker `dev_tools`. A base é o repositório `insper-riscv/Platform` com os seus módulos.

## 1. Programas do projeto

A aba **Programas** trabalha sobre os programas de `tests/c` e `tests/asm`. Um projeto criado com alguma linguagem marcada já traz o programa `tests/c/ola`.

| Ação | O que faz | Onde aparece |
| :--- | :--- | :--- |
| **Compilar** | Compila os programas do projeto | Todo projeto |
| **Rodar no Spike** | Roda os programas no simulador de instruções Spike | Todo projeto |
| **Simular (GHDL/cocotb)** | Roda os programas no hardware simulado | Alvos de simulação e ASIC |

## 2. Aplicações em C, C++ e Rust

Num projeto novo, a aba **Software** cria as aplicações em `software/<c|cpp|rust>`, com o SDK da base (`hardware/Platform/sdk`) e os drivers dos periféricos da plataforma. Depois de **Gerar**, os drivers são atualizados; **Atualizar drivers** os atualiza a qualquer momento.

1. Na linguagem que quiser, clique em **Criar em C**, **Criar em C++** ou **Criar em Rust**. As marcadas na criação do projeto já vêm criadas.
2. Clique em **Abrir no VS Code** e escolha **Reopen in Container**.
3. Use as tarefas `RV32:`. O guia está em `hardware/Platform/sdk/README.md`, dentro do projeto.

A aplicação exige um núcleo RV32I, memória de instruções, memória de dados e as áreas reservadas `stdout`, `tohost` e `fromhost`.

A imagem `dev_tools` traz as bibliotecas C e C++ (libc, libm, libstdc++ e libsupc++) das combinações de extensões mais usadas. Num projeto com aplicação, o app confere as do núcleo ao criar o projeto, ao criar uma aplicação e ao **Salvar** ou **Gerar**. Quando faltam, ele as gera em `hardware/build/libs`, com uma barra de progresso e o botão **Cancelar**. A primeira geração leva cerca de 2 minutos, e as seguintes reaproveitam os arquivos da pasta. A barra segue o tempo estimado, porque o gerador não informa quanto falta. Uma falha mantém o projeto salvo, mostra a causa, e o app tenta de novo no próximo **Salvar** ou **Gerar**.

## 3. Vídeo

No cartão de vídeo VGA, **Modo de vídeo** lista os modos da placa. O PLL é o circuito da FPGA que gera os relógios. Nem todo modo tem um relógio de pixel que o PLL faça com os relógios do projeto, e o Tools recusa os que não têm.

## 4. Compilar a FPGA e gravar a placa

Compilar o hardware e programar a placa requer o Quartus no computador.

1. Instale o Quartus Prime Lite em `/opt/altera_lite`. Para outro lugar ou outra versão, veja as [variáveis de ambiente](settings.md).
2. Num projeto de placa, salve ou gere as alterações e abra a aba **Programas**.
3. Clique em **Compilar a FPGA**. Ao terminar, o app mostra a ocupação da lógica e se o tempo fechou.
4. Ligue a placa pelo cabo USB-Blaster e compile um programa com o botão **Compilar**.
5. Escolha o programa e clique em **Gravar a placa**. O app pergunta antes, compila a FPGA com o programa embutido e grava.
6. Com a placa já gravada, **Conferir na placa** carrega o programa escolhido e confere o resultado, sem compilar a FPGA.

Se outra pessoa estiver com a placa neste computador, a gravação espera a vez. A gravação exige a imagem `dev_tools` com o Tools 1.52.0 ou mais novo.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
