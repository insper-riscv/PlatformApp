# ASIC, migração e projetos antigos

🌐 [Português](asic-and-migration.md) · [English](../en/asic-and-migration.md)

Os nomes em negrito são os rótulos da tela. O Tools é o `riscv-tools`, que o app roda na imagem Docker `dev_tools`. A base é o repositório `insper-riscv/Platform` com os seus módulos.

## 1. Projetos ASIC

O alvo ASIC aparece na criação quando a base o oferece e precisa do Tools 1.51.0 ou mais novo. Um projeto ASIC não tem placa e ganha a aba **ASIC**, que trabalha sobre o arquivo salvo.

| Ação | O que faz |
| :--- | :--- |
| **Gerar projeto ASIC** | Escreve o topo, as restrições de tempo, a lista de fontes e o manifesto de macros |
| **Conferir netlist** | Sintetiza o projeto e mostra o relatório |

O relatório traz os erros, as macros, as caixas-pretas encontradas, os bits sem reset e as células. A conferência é estrutural; rode os programas em **Simular (GHDL/cocotb)** antes de considerar a netlist verificada.

## 2. Migrar para outra placa

Num projeto de placa salvo, o botão **Migrar para outra placa**, na barra do editor, cria um projeto novo para outra placa. O original não é alterado. O botão aparece quando o Tools da imagem tem o comando `project migrate`.

1. Escolha a placa nova e a pasta do projeto novo, que não pode existir.
2. Clique em **Analisar**. O app mostra o que vai e as pendências, sem gravar nada.
3. Clique em **Criar o projeto**. Ele abre com a lista **Pendências da migração** na primeira aba.
4. Resolva cada pendência por uma das opções, ou ajuste na aba indicada e salve.

Enquanto houver uma pendência marcada como erro, o hardware não é gerado.

## 3. Projetos antigos

Projetos com a pasta `Insper-RISC-V/` usam o formato antigo. Eles abrem para conferir, editar e gerar, com estes limites.

| Parte | Comportamento no formato antigo |
| :--- | :--- |
| Alterações | O Tools não deriva endereços nem interrupções a partir delas; ajuste à mão o que decorrer |
| Aba **Software** | Só atualiza os drivers de uma aplicação C ou Rust já existente, com o SDK instalado no próprio projeto |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
