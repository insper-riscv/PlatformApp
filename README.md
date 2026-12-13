# PlatformApp

🌐 [Português](README.md) · [English](README.en.md)

Aplicativo Flutter para Linux que cria e edita projetos Insper-RISC-V. As escolhas são do usuário; quem gera, confere e grava os arquivos é o `riscv-tools`, que o app roda na imagem Docker `dev_tools`.

A interface está em português; os nomes em negrito neste documento são os rótulos da tela.

## 1. Instalar

### 1.1. Requisitos

1. Linux x86_64 com glibc 2.34 ou mais nova e GTK 3.
2. Docker, e o seu usuário com permissão para rodar contêineres (`docker run hello-world` funciona sem `sudo`).
3. Acesso à internet na primeira abertura, para baixar a imagem `dev_tools` e a base.
4. A imagem `dev_tools` com o Tools 1.49.0 ou mais novo. Com uma imagem mais antiga o app avisa e não segue. Os recursos que o `describe` da imagem não informa ficam escondidos.

### 1.2. Gerar o pacote

Numa máquina com o Flutter 3.50, na pasta do repositório:

```bash
tool/build_package.sh
```

Os arquivos saem em `dist/`: o `tar.gz`, o `.deb` (quando há o `dpkg-deb`) e o `SHA256SUMS`. Para usar um Flutter fora do `PATH`, passe `FLUTTER=/caminho/bin/flutter`. O pacote exige uma glibc pelo menos tão nova quanto a que o executável pede, então compile numa distribuição tão antiga quanto a mais antiga em que ele vai rodar.

### 1.3. Instalar o pacote

Confira o que recebeu:

```bash
sha256sum -c SHA256SUMS --ignore-missing
```

Depois use um dos dois formatos.

| Formato | Instalar | Remover |
| :--- | :--- | :--- |
| `.deb`, para todos os usuários | `sudo apt install ./platformapp_*_amd64.deb` | `sudo apt remove platformapp` |
| `tar.gz`, só para o seu usuário, em `~/.local/opt/platformapp` | extraia e rode `./install.sh` | `./uninstall.sh` da pasta extraída |

O app aparece no menu como **PlatformApp**. Pelo terminal o comando é `platformapp`; no `tar.gz` ele fica em `~/.local/bin`, que precisa estar no `PATH`.

Remover o app mantém os projetos, as preferências e a base baixada.

### 1.4. Primeira abertura

1. Abra o app e espere o download da imagem `dev_tools`, que leva alguns minutos.
2. Espere a base ficar pronta. A base é a `insper-riscv/Platform` com os quatro módulos, guardada em `~/.cache/riscv-tools/base`.

### 1.5. Telas com escalas diferentes

No Wayland, com telas de escalas diferentes (por exemplo 125% numa e 100% na outra), o app desenha sem a GPU para a interface sair no tamanho certo em todas. Se uma tela de outra escala for ligada com o app aberto e a interface aparecer grande ou pequena demais, feche e abra o app.

## 2. Criar um projeto

A tela inicial tem dois modos, **Criar projeto** e **Abrir existente**. Para abrir, informe a **Pasta do projeto** (ou use **Escolher**) e clique em **Abrir**. A pasta em que os projetos novos são criados começa em `~/Insper-Projects`, e a última escolhida fica guardada nas preferências.

A criação tem quatro páginas. Use **Próximo** e **Voltar**, ou clique no nome da página.

1. **Início:** dê um nome, escolha a pasta (**Criar dentro de**), o alvo e a placa. As etiquetas mostram o que a placa tem. Marque as linguagens (C, C++ e Rust) que quer preparar; cada uma ganha a sua pasta em `software/`.
2. **Core:** escolha a base e as extensões. Um projeto novo começa sem nenhuma extensão marcada. As que a memória ou o barramento exigem ficam ligadas e travadas (seção 3.9).
3. **Memória:** ajuste o barramento de endereços, a memória de inicialização, o tipo, o endereço e o tamanho das memórias de instruções e de dados e as caches. A memória de inicialização vai de 512 B a 128 MB, limitada pela memória interna da FPGA, e começa sempre em zero; as instruções vêm depois dela e os dados depois das instruções. Num projeto de placa novo, a BOOT_MEMORY tem 2K, as instruções e os dados ficam na RAM interna do Core, em blocos de RAM, e as caches vêm desligadas. Numa placa, a chave **Bancos A/B** vem ligada; desligada, o programa usa a memória de instruções inteira e o boot salta direto para ele (seção 3.10). A chave precisa do Tools 1.55.0 ou mais novo.
4. **Periféricos:** acrescente, ajuste ou remova periféricos (em **Pinos da placa por sinal**, escolha o pino de cada sinal ou deixe o padrão da placa), confira com **Conferir** e clique em **Criar projeto**. **Cancelar** interrompe a operação em andamento. Um periférico de grupos (LEDs, chaves, botões, display e GPIO) pode ser acrescentado de novo enquanto houver pino livre. O bloco novo leva os pinos livres e tem o seu próprio endereço.

Ao sair da primeira página o Tools monta um rascunho do projeto numa pasta provisória `.criando-*`, e as outras páginas editam esse rascunho. **Criar projeto** grava as escolhas, gera o hardware e leva o projeto para a pasta escolhida.

Quando a base local fica para trás, a primeira página avisa e oferece **Atualizar a base**.

Fechar a janela também cancela o que estiver em andamento: o app encerra o contêiner e apaga a pasta provisória antes de sair. Se o processo for morto à força, apague à mão a pasta `.criando-*` que sobrar na pasta de projetos e pare o contêiner `platformapp-*` que aparecer em `docker ps`.

Os alvos que aparecem como indisponíveis são os que a versão do Tools não cria.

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

## 3. Editar

| Ação | O que faz |
| :--- | :--- |
| Conferir | Valida a plataforma, ou as alterações pendentes, sem gravar |
| Salvar | Grava as alterações, mantendo os comentários do arquivo |
| Gerar | Grava e gera o hardware |
| Descartar | Volta ao que está no arquivo |
| Reler | Lê o arquivo de novo |

Se o Tools encontra um erro, nada é gravado e os achados aparecem na parte de baixo da tela.

O editor tem uma aba para cada assunto.

| Aba | O que mostra |
| :--- | :--- |
| Visão geral | O painel do projeto (seção 3.7) |
| Núcleo | A base e as extensões, no mesmo formulário da criação |
| Memória | As memórias, no mesmo formulário da criação |
| Periféricos | Os periféricos e o console, no mesmo formulário da criação |
| Outros | As seções do `platform.yaml` que nenhuma outra aba cobre, editáveis campo a campo |
| Diagrama | Os diagramas do sistema e do núcleo (seção 3.8) |
| Programas | Compilar, rodar e simular os programas, e a FPGA numa placa (seções 3.3 e 5) |
| Software | As aplicações C, C++ e Rust (seção 3.5) |
| ASIC | A geração e a conferência da netlist, só no alvo ASIC (seção 3.4) |

O que os formulários de **Núcleo**, **Memória** e **Periféricos** não cobrem continua editável no bloco **Todos os campos** de cada uma. Projetos no formato antigo mostram a Memória só pelos campos.

Os tipos de cada lado, o lugar em que cada um vale e quantos cabem vêm do `describe` da placa (`memory_support`). Com uma imagem do Tools que não o informa, o tipo das memórias só é mostrado.

| Grupo no seletor | Tipo | Observação |
| :--- | :--- | :--- |
| RAM interna do Core | Em blocos de RAM, dentro do Core, sem cache | Nas instruções vale sozinha ou como a primeira de várias; nos dados, sozinha ou entre várias, em qualquer posição |
| RAM interna do Core | Em LUTs, dentro do Core, sem cache | Aparece quando `limits.onchip_storage` e o `storage` da placa trazem `lut`; grava `storage: lut` |
| Memória simulada na FPGA | Em blocos de RAM ou em LUTs, no barramento, com o atraso de um chip | LUTs comportam poucos KB e aparecem quando o Tools as oferece |
| Chips da placa | FLASH NOR, SDRAM e SRAM | Só os chips que a placa tem |

Os avisos de memória em LUTs vêm do `memory_support.logic` e são só ajuda: o que cabe em LUTs, que sem MLAB a primeira memória de instruções é uma ROM e só muda gerando o bitstream de novo, e que a JTAG não alcança a RAM de dados em LUTs. Nada é recusado pelo app; o `fit` do Tools é quem confere o cabimento.

Quando `limits.boot_storage` traz `lut`, o cartão da BOOT_MEMORY ganha a chave **Guardar a BOOT_MEMORY em LUTs**, que grava `memory.boot.storage: lut`. Em blocos de RAM, o padrão, nada é escrito. Uma base sem esses campos só oferece blocos de RAM.

Ao trocar o tipo, o app ajusta o barramento, o tamanho e o relógio da memória externa. Todo tamanho numa memória externa mostra a capacidade do chip. Confira o tamanho e use **Conferir**.

### 3.1. Várias memórias

Os botões **memória de instruções** e **memória de dados** acrescentam memórias depois da primeira, e cada uma pode ser removida. Eles exigem uma base cujo módulo Memory tenha o decodificador de faixas de endereço.

1. A primeira de instruções vem colada na BOOT_MEMORY. As seguintes começam onde a anterior termina, ou no endereço escrito. Depois de uma primeira dentro do Core, a segunda começa no fim da janela de potência de dois que cobre a BOOT_MEMORY e essa memória. O app avisa quando sobra um intervalo.
2. Os dados ficam em endereços seguidos (ou livres, veja abaixo). A de maior endereço guarda `stdout`, `tohost`, `fromhost` e a pilha.
3. Todas as instruções ficam antes dos dados. Quando preciso, o app empurra a RAM.
4. Cada lado tem uma cache, na primeira memória que a aceita. Com a primeira de instruções dentro do Core, a cache fica na memória seguinte. O tamanho inicial vem da base (4096 bits no alvo FPGA).
5. Uma memória que não é gravada com a placa já ligada traz esse aviso, assim como a de LUTs nos dados, que a JTAG não alcança.

Quando `limits.data_free_base` é verdadeiro, as memórias de dados são livres como as de instruções: cada uma ganha o campo **Endereço inicial**, em qualquer ordem da lista. Vazio, ela segue a anterior (a primeira começa em `0x40000000`, ou no próximo MiB depois das instruções). A única regra do app é a do endereço: BOOT em 0, a primeira de instruções colada nela, e as demais livres. O Tools recusa sobreposição e base que não é múltipla de 1 KiB, e o `fit` e o `check` dão os limites físicos.

1. O que fica entre duas memórias de dados é um buraco, que lê zero e descarta escritas sem falha de acesso. O app o mostra entre as memórias e no mapa de endereços do lado, em ordem de endereço (início e fim de cada memória), lido de `resolved.holes` e `resolved.memories` do `platform show` quando o arquivo está salvo, e calculado do que está na tela quando há alteração pendente.
2. Os papéis (`resolved.data_roles`) aparecem em cada memória: a de maior endereço guarda `stdout`, `tohost`, `fromhost` e a pilha; a cache fica na primeira que não é `onchip`; o `fetch` fica na que o liga.
3. As memórias fora da corrente colada ao programa aparecem no `.specs` e em `rv32_platform.h` como `__data<n>` e `RV32_DATA<n>_BASE`, e o programa usa esses símbolos (por exemplo `extern char __data0[];`).
4. Sem esse limite, o app mantém os dados contíguos, com a `base` só na primeira.

Um programa grande, como o do DOOM, usa a primeira memória de instruções dentro do Core, a segunda na SDRAM e os dados na mesma SDRAM.

### 3.2. Chip dividido

Com instruções e dados no mesmo chip (SDRAM ou SRAM), aparece o bloco **Divisão**. Os dados ficam no começo do chip e as instruções no topo. Mude o tamanho de um lado e o outro recebe o resto. Da parte das instruções, o começo que corresponde ao que vem antes delas no mapa, como a BOOT_MEMORY, fica sem uso. Num chip de 64 MB, 4M de instruções e 60M de dados dão um programa de 4M menos a BOOT.

### 3.3. Vídeo e programas

No cartão de vídeo VGA, **Modo de vídeo** lista os modos da placa. Nem todo modo tem um relógio de pixel que o PLL faça com os relógios do projeto, e o Tools recusa os que não têm.

A aba **Programas** tem **Compilar**, que compila os programas do projeto (`tests/c` e `tests/asm`), e **Rodar no Spike**, que os roda no Spike. Nos alvos de simulação e ASIC, **Simular (GHDL/cocotb)** os roda no hardware. Um projeto criado com alguma linguagem marcada já traz o programa `tests/c/ola`.

### 3.4. Projetos ASIC

O alvo ASIC aparece na criação quando a base o oferece e precisa do Tools 1.51.0 ou mais novo na imagem `dev_tools`. Um projeto ASIC não tem placa e ganha a aba **ASIC**, que trabalha sobre o arquivo salvo.

| Ação | O que faz |
| :--- | :--- |
| Gerar projeto ASIC | Escreve o topo, as restrições de tempo, a lista de fontes e o manifesto de macros |
| Conferir netlist | Sintetiza o projeto e mostra o relatório |

O relatório traz os erros, as macros, as caixas-pretas encontradas, os bits sem reset e as células. A conferência é estrutural; rode os programas em **Simular (GHDL/cocotb)** antes de considerar a netlist verificada.

### 3.5. Aplicação C, C++ ou Rust

Num projeto novo, a aba **Software** cria as aplicações em C, C++ e Rust, cada uma em `software/<c|cpp|rust>`, com o SDK da base (`hardware/Platform/sdk`) e os drivers dos periféricos da plataforma. Depois de **Gerar**, os drivers são atualizados; **Atualizar drivers** os atualiza a qualquer momento.

1. Na linguagem que quiser, clique em **Criar em C**, **Criar em C++** ou **Criar em Rust**. As marcadas na criação do projeto já vêm criadas.
2. Clique em **Abrir no VS Code** e escolha **Reopen in Container**.
3. Use as tarefas `RV32:`. O guia está em `hardware/Platform/sdk/README.md`.

A aplicação exige um núcleo RV32I, memória de instruções, memória de dados e as áreas reservadas `stdout`, `tohost` e `fromhost`.

### 3.6. Migrar para outra placa

Num projeto de placa salvo, o botão **Migrar para outra placa**, na barra do editor, cria um projeto novo para outra placa. O original não é alterado. O botão aparece quando o `riscv-tools` da imagem tem o `project migrate`.

1. Escolha a placa nova e a pasta do projeto novo, que não pode existir.
2. Clique em **Analisar**. O app mostra o que vai e as pendências, sem gravar nada.
3. Clique em **Criar o projeto**. Ele abre com a lista **Pendências da migração** na primeira aba.
4. Resolva cada pendência por uma das opções, ou ajuste na aba indicada e salve.

Enquanto houver uma pendência marcada como erro, o hardware não é gerado.

### 3.7. Visão geral

A aba mostra o projeto em cartões, sem formulário.

| Cartão | Conteúdo |
| :--- | :--- |
| Resumo do projeto | Nome, alvo, placa, o caminho do `platform.yaml`, se há alterações não salvas e o resultado da última conferência desta sessão, com o botão **Conferir agora** |
| Núcleo | A base, as extensões ligadas, as disponíveis e desligadas e o perfil formado, com o botão **Editar** |
| Mapa de memória | Os blocos em ordem de endereço, com início e fim de cada um, e os buracos entre eles |
| Janelas de periféricos | O endereço de início e o tamanho de cada janela |
| Recursos da placa | A família, o dispositivo e as notas da placa |
| Pinos da placa | Nome, pino, direção e se o pino foi conferido, com busca |

Num projeto migrado, a lista **Pendências da migração** aparece no alto. Os botões **Editar** levam à aba do assunto.

### 3.8. Diagrama

A aba traz o diagrama do **Sistema (do arquivo salvo)**, o diagrama do **Núcleo**, que acompanha as extensões que estão na tela, e uma legenda com uma linha por extensão ligada. Cada linha lista o que a extensão acrescenta (`+`) e o que ela muda (`~`).

Cada diagrama abre ajustado à área, para ser visto inteiro, e o zoom vai de 0,1x a 3x.

| Gesto ou botão | Efeito |
| :--- | :--- |
| Roda do mouse | Rola a página |
| Ctrl e roda | Muda o zoom em torno do cursor |
| **Aumentar** e **Diminuir** | Mudam o zoom em 25% por clique, em torno do centro |
| **Ajustar à área** | Mostra o desenho inteiro de novo |
| Arrastar | Move o desenho |

### 3.9. Extensões que o app liga sozinho

O Tools recusa uma plataforma que precisa de uma extensão e não a tem, então o app liga a extensão no momento em que a escolha de memória ou de barramento a exige. Duas extensões entram nesse caso.

| Extensão | O que faz | O app liga quando |
| :--- | :--- | :--- |
| Zifencei | Dá a instrução `fence.i`, que sincroniza a busca de instruções | Existe uma cache de instruções, uma memória de instruções no barramento ou uma RAM de dados que a busca de instruções alcança (`fetch`); uma cache só de dados não conta |
| AccessFaults, com o Zicsr | Gera falha de acesso para endereços fora do mapa; o Zicsr traz os registradores de controle e status que ela usa | O barramento de endereços tem menos bits que o XLEN do núcleo |

A busca pode guardar uma cópia do código mais velha que a que a BOOT_MEMORY gravou, e só o `fence.i` a faz enxergá-la. Na aba **Núcleo** (e na página **Core** da criação), cada extensão ligada assim aparece marcada e travada, com o motivo. O app nunca desliga uma extensão: quando o motivo some, ela continua marcada, mas solta, e pode ser desligada à mão.

### 3.10. Bancos A/B

Num projeto de placa, só a primeira memória de instruções leva os bancos A/B, seja qual for o tipo dela. A chave **Bancos A/B** na aba **Memória** vem ligada; com ela ligada, uma atualização grava um banco e mantém o outro, e o programa precisa caber em um banco.

1. O tamanho mínimo da primeira memória de instruções é de dois setores de 4K, um para cada banco, e o tamanho é sempre múltiplo de 4K. O app ajusta o valor quando ele não atende.
2. Quando a BOOT_MEMORY tem menos de 4K, a primeira memória de instruções começa em 4K, o alinhamento dos bancos.
3. Com a chave desligada, o programa usa toda a memória de instruções e o boot salta direto para ele.

Os alvos sem placa não têm bancos A/B.

## 4. Projetos antigos

Projetos criados por versões anteriores, com a pasta `Insper-RISC-V/`, continuam abrindo para conferir, editar e gerar. Neles o Tools não deriva endereços nem interrupções a partir de uma alteração, então ajuste o que decorrer dela à mão.

Neles a aba **Software** só atualiza os drivers de uma aplicação C ou Rust que já exista, com o SDK instalado no próprio checkout.

## 5. Compilar a FPGA e gravar a placa

Compilar o hardware e programar a placa requer o Quartus no computador.

1. Instale o Quartus Prime Lite em `/opt/altera_lite`. Para outro lugar ou outra versão, defina `QUARTUS_ROOT` e `QUARTUS_VERSION` antes de abrir o app; a versão padrão é `25.1std`.
2. Num projeto de placa, salve ou gere as alterações e abra a aba **Programas**.
3. Clique em **Compilar a FPGA**. Ao terminar, o app mostra a ocupação da lógica e se o tempo fechou.
4. Para gravar, ligue a placa pelo cabo USB-Blaster e compile um programa com o botão **Compilar**.
5. Escolha o programa e clique em **Gravar a placa**. O app pergunta antes, compila a FPGA com o programa embutido e grava. Se outra pessoa estiver com a placa neste computador, ele espera a vez.
6. Com a placa já gravada, **Conferir na placa** carrega o programa escolhido e confere o resultado, sem compilar a FPGA.

A gravação exige a imagem `dev_tools` com o Tools 1.52.0 ou mais novo.

## 6. Configurações

O botão **Configurações**, na barra da tela inicial, abre dois cartões. Um ponto na engrenagem avisa que a base ou a imagem tem atualização.

| Cartão | O que mostra | Ações |
| :--- | :--- | :--- |
| Base (Platform e módulos) | A situação, a origem, a pasta, os módulos e os commits da Platform, local e remoto | **Origem para baixar de novo**, que vazio usa `insper-riscv/Platform` e vale quando não há cópia na pasta da base; **Baixar a base** ou **Atualizar a base** |
| Tools (imagem Docker dev_tools) | A situação, a imagem em uso, o digest em uso e o do GitHub (GHCR) e a data de criação | **Baixar imagem** ou **Atualizar imagem** |

**Verificar atualizações**, na barra da própria tela, consulta de novo o GitHub e a imagem.

## 7. Desenvolvimento

As variáveis de ambiente que o app e o pacote leem são estas.

| Variável | Efeito |
| :--- | :--- |
| `PLATFORMAPP_TOOLS_IMAGE` | Usa a imagem do Tools indicada (`nome:etiqueta`), montada no computador, e não a baixa |
| `QUARTUS_ROOT` | Pasta do Quartus, padrão `/opt/altera_lite` |
| `QUARTUS_VERSION` | Versão do Quartus, padrão `25.1std` |
| `XDG_CACHE_HOME` | Muda a pasta do cache; a base fica em `$XDG_CACHE_HOME/riscv-tools/base`, e sem a variável em `~/.cache/riscv-tools/base` |
| `XDG_DATA_HOME` | Muda a pasta em que o `install.sh` e o `uninstall.sh` do `tar.gz` põem o atalho e o ícone, padrão `~/.local/share` |
| `XDG_RUNTIME_DIR` | Onde o app procura o socket do Docker sem root, quando não há `/var/run/docker.sock` |
| `FLUTTER_LINUX_RENDERER` | Quando definida, o app não escolhe sozinho o desenho por software das telas de escalas diferentes (seção 1.5) |
| `FLUTTER` | Caminho do `flutter` usado pelo `tool/build_package.sh` (seção 1.2) |

Os comandos de verificação, as variáveis dos testes e os scripts de `tool/` estão no [guia de contribuição](CONTRIBUTING.md).

## 8. Licença

O repositório é distribuído sob a [Apache License, Version 2.0](LICENSE).

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](LICENSE).
