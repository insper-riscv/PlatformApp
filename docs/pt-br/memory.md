# Memória

🌐 [Português](memory.md) · [English](../en/memory.md)

Este documento detalha a aba **Memória**, que é também a página **Memória** da criação. Os nomes em negrito são os rótulos da tela.

| Termo | Significado |
| :--- | :--- |
| Tools | O `riscv-tools`, que gera, confere e grava os arquivos |
| Core | O processador do projeto |
| BOOT_MEMORY | A memória de inicialização, no endereço zero |
| Base | O repositório `insper-riscv/Platform` com os seus módulos |
| `platform.yaml` | O arquivo que descreve o hardware do projeto |

## 1. Tipos de memória

Os tipos de cada lado, o lugar em que cada um vale e quantos cabem vêm do comando `describe` da placa (`memory_support`). Com uma imagem do Tools que não o informa, o tipo das memórias só é mostrado.

| Grupo no seletor | Tipo | Observação |
| :--- | :--- | :--- |
| **RAM interna do Core** | Em blocos de RAM, dentro do Core, sem cache | Veja os lugares abaixo |
| **RAM interna do Core** | Em LUTs, dentro do Core, sem cache | Aparece quando `limits.onchip_storage` e o `storage` da placa trazem `lut`; grava `storage: lut` |
| **Memória simulada na FPGA** | Em blocos de RAM ou em LUTs, no barramento, com o atraso de um chip | LUTs comportam poucos KB e aparecem quando o Tools as oferece |
| **Chips da placa** | FLASH NOR, SDRAM e SRAM | Só os chips que a placa tem |

A memória interna do Core em blocos de RAM vale nestes lugares.

| Lado | Onde vale |
| :--- | :--- |
| Instruções | Sozinha ou como a primeira de várias |
| Dados | Sozinha ou entre várias, em qualquer posição |

### 1.1. Memórias em LUTs

Os avisos vêm do `memory_support.logic` e são só ajuda. O app não recusa nada; o comando `fit` do Tools é quem confere o cabimento. Os avisos tratam destes pontos.

1. O que cabe em LUTs.
2. Sem MLAB, a primeira memória de instruções é uma ROM e só muda gerando o bitstream de novo.
3. A JTAG não alcança a memória de dados em LUTs.

Quando `limits.boot_storage` traz `lut`, o cartão da BOOT_MEMORY ganha a chave **Guardar a BOOT_MEMORY em LUTs**, que grava `memory.boot.storage: lut`. Em blocos de RAM, o padrão, nada é escrito. Uma base sem esses campos só oferece blocos de RAM.

Ao trocar o tipo, o app ajusta o barramento, o tamanho e o relógio da memória externa. Todo tamanho numa memória externa mostra a capacidade do chip. Confira o tamanho e use **Conferir**.

### 1.2. Endereços automáticos

Cada campo **Endereço inicial** aceita `auto`, e o lápis do campo o escreve. Ao gravar, o Tools escolhe o endereço e o arquivo guarda o número. O `auto` precisa do Tools 1.83.0 ou mais novo.

### 1.3. Largura do endereço

A **Largura do endereço** vai de 1 até o XLEN do núcleo. O mínimo de cada projeto é o que as memórias e os periféricos ocupam, e **Conferir** avisa quando eles não cabem.

## 2. Várias memórias

Os botões **memória de instruções** e **memória de dados** acrescentam memórias depois da primeira, e cada uma pode ser removida. Eles exigem uma base cujo módulo Memory tenha o decodificador de faixas de endereço.

### 2.1. Ordem no mapa

1. A primeira memória de instruções vem colada na BOOT_MEMORY.
2. Cada uma das seguintes começa onde a anterior termina, ou no endereço escrito.
3. Todas as instruções ficam antes dos dados. Quando preciso, o app empurra a memória de dados.
4. Os dados ficam em endereços seguidos, ou livres (seção 2.3).
5. A memória de dados de maior endereço guarda `stdout`, `tohost`, `fromhost` e a pilha.

Quando a primeira memória de instruções fica dentro do Core, a segunda começa no fim de uma janela de potência de dois. Essa janela cobre a BOOT_MEMORY e a primeira memória. O app avisa quando sobra um intervalo.

### 2.2. Caches

Cada lado tem uma cache, na primeira memória que a aceita. Com a primeira memória de instruções dentro do Core, a cache fica na memória seguinte. O tamanho inicial vem da base (4096 bits no alvo FPGA).

Uma memória que não é gravada com a placa já ligada traz esse aviso no app. A memória de dados em LUTs também, porque a JTAG não a alcança.

### 2.3. Memórias de dados em endereços livres

Quando `limits.data_free_base` é verdadeiro, as memórias de dados são livres como as de instruções. Cada uma ganha o campo **Endereço inicial**, em qualquer ordem da lista.

| Campo vazio em | Onde a memória começa |
| :--- | :--- |
| Primeira memória de dados | Em `0x40000000`, ou no próximo MiB depois das instruções |
| Demais memórias de dados | No fim da anterior |

A única regra de endereço do app é BOOT_MEMORY em zero, a primeira memória de instruções colada nela e as demais livres. O Tools recusa sobreposição e endereço inicial que não é múltiplo de 1 KiB. Os comandos `fit` e `check` dão os limites físicos.

1. O que fica entre duas memórias de dados é um buraco, que lê zero e descarta escritas sem falha de acesso.
2. O app mostra o buraco entre as memórias e no mapa de endereços do lado, com início e fim de cada memória.
3. Os papéis (`resolved.data_roles`) aparecem em cada memória.
4. As memórias fora da corrente colada ao programa aparecem no `.specs` e em `rv32_platform.h` como `__data<n>` e `RV32_DATA<n>_BASE`.

O programa usa esses símbolos para chegar às memórias fora da corrente, por exemplo `extern char __data0[];`.

| Papel | Memória que o recebe |
| :--- | :--- |
| `stdout`, `tohost`, `fromhost` e pilha | A de maior endereço |
| Cache | A primeira que não é `onchip` |
| Busca de instruções (`fetch`) | A que o liga |

Com o arquivo salvo, o mapa vem de `resolved.holes` e `resolved.memories` do comando `platform show`. Com alterações pendentes, o app o calcula do que está na tela.

Sem o limite `data_free_base`, o app mantém os dados contíguos, com o endereço inicial só na primeira.

### 2.4. Programas grandes

Um programa grande, como o do DOOM, usa a primeira memória de instruções dentro do Core, a segunda na SDRAM e os dados na mesma SDRAM.

## 3. Chip dividido

Com instruções e dados no mesmo chip (SDRAM ou SRAM), aparece o bloco **Divisão**. Os dados ficam no começo do chip e as instruções no topo. Mude o tamanho de um lado e o outro recebe o resto.

Da parte das instruções, o começo que corresponde ao que vem antes delas no mapa, como a BOOT_MEMORY, fica sem uso. Num chip de 64 MB, 4M de instruções e 60M de dados dão um programa de 4M menos a BOOT_MEMORY.

## 4. Bancos A/B

Num projeto de placa, só a primeira memória de instruções leva os bancos A/B, seja qual for o tipo dela. A chave **Bancos A/B** vem ligada. Com ela ligada, uma atualização grava um banco e mantém o outro, e o programa precisa caber em um banco.

1. O tamanho mínimo da primeira memória de instruções é de dois setores, um para cada banco.
2. O tamanho é sempre múltiplo do setor, e o app ajusta o valor quando ele não atende.
3. Quando a BOOT_MEMORY tem menos de 4K, a primeira memória de instruções começa em 4K.
4. Com a chave desligada, o programa usa toda a memória de instruções e o boot salta direto para ele.

O setor depende da primeira memória de instruções.

| Memória | Setor |
| :--- | :--- |
| FLASH NOR | 4K |
| Com `sector_bytes` no arquivo | O valor escrito |
| RAM interna do Core, simulada, SDRAM ou SRAM | 1K, com um Tools 1.83.0 ou mais novo (antes dele, 4K) |

A chave precisa do Tools 1.55.0 ou mais novo. Os alvos sem placa não têm bancos A/B.

## 5. Extensões que o app liga sozinho

O Tools recusa uma plataforma que precisa de uma extensão e não a tem. Por isso o app liga a extensão no momento em que a escolha de memória ou de barramento a exige.

| Extensão | O que faz | O app liga quando |
| :--- | :--- | :--- |
| Zifencei | Dá a instrução `fence.i`, que sincroniza a busca de instruções | A busca pode ler uma memória que muda (seção 5.1) |
| AccessFaults, com o Zicsr | Gera falha de acesso fora do mapa | O barramento de endereços tem menos bits que o XLEN do núcleo |

O XLEN é a largura dos registradores do processador. O Zicsr traz os registradores de controle e status que a falha de acesso usa.

### 5.1. Quando o Zifencei é ligado

Basta uma destas condições.

1. Existe uma cache de instruções.
2. Existe uma memória de instruções no barramento.
3. Existe uma memória de dados que a busca de instruções alcança (`fetch`).

Uma cache só de dados não conta. A busca pode guardar uma cópia do código mais velha que a que a BOOT_MEMORY gravou, e só o `fence.i` a faz enxergar a nova.

### 5.2. Como aparece na tela

Na aba **Núcleo** (e na página **Core** da criação), cada extensão ligada assim aparece marcada e travada, com o motivo. O app nunca desliga uma extensão. Quando o motivo some, ela continua marcada, mas solta, e pode ser desligada à mão.

Sempre que uma escolha, em qualquer página, liga ou desliga outra extensão, um pop-up diz o que mudou e por quê (por exemplo, o `M` liga o `Zmmul`, que ele já inclui; um `addr_t` estreito liga o `AccessFaults` e o `Zicsr`; um CLINT ou PLIC que entra no mapa liga o `Zicsr`, o `Interrupts` e o `AccessFaults`). O pop-up só informa; a extensão segue as regras acima.

### 5.3. Tabela de regras: que escolha trava o quê

Cada linha é uma regra do Tools. A coluna **Trava** diz o que fica ligado e travado enquanto a escolha existir; as extensões listadas só em **Pede** vêm junto, também travadas.

| Escolha | Trava | Pede | Regra do Tools |
| :--- | :--- | :--- | :--- |
| `M` | `Zmmul` (incluído) | | M implica Zmmul |
| `Zicntr` ou `Zihpm` | `Zicsr` (incluído) | | Contadores exigem Zicsr |
| `Interrupts` | `Zicsr` | | Interrupções exigem Zicsr |
| `AccessFaults` | `Zicsr` | | Falhas de acesso exigem Zicsr |
| `Sscofpmf` | `Zihpm`, `Interrupts` | `Zicsr` | Sscofpmf exige Zihpm e interrupções |
| `addr_t` menor que o XLEN | `AccessFaults` | `Zicsr` | V-A5 |
| Cache de instruções | `Zifencei` | | V-I2 |
| Memória de instruções no barramento | `Zifencei` | | V-I2 |
| RAM que a busca alcança (`fetch`) | `Zifencei` | | V-I2 |
| CLINT ou PLIC no mapa | `Interrupts`, `AccessFaults` | `Zicsr` | O Tools liga junto e a tela diz que exigem Interrupts |

Duas observações. O `Interrupts` e o `AccessFaults` por causa do CLINT ou do PLIC só ficam travados depois que o app os liga; um projeto que já tinha o CLINT sem eles não é alterado. E a cache só é oferecida numa memória no barramento, então as regras V-C1 e V-C2 (cache sem barramento) não aparecem como pop-up.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
