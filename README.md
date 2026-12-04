# PlatformApp

Aplicativo Flutter para Linux que cria e edita projetos Insper-RISC-V. As escolhas são do usuário; quem gera, confere e grava os arquivos é o `riscv-tools`, que o app roda na imagem Docker `dev_tools`.

## 1. Instalar

### 1.1 Requisitos

1. Linux x86_64 com glibc 2.34 ou mais nova e GTK 3.
2. Docker, e o seu usuário com permissão para rodar contêineres (`docker run hello-world` funciona sem `sudo`).
3. Acesso à internet na primeira abertura, para baixar a imagem `dev_tools` e a base.
4. A imagem `dev_tools` com o Tools 1.49.0 ou mais novo. Com uma imagem mais antiga o app avisa e não segue.

### 1.2 Gerar o pacote

Numa máquina com o Flutter 3.50, na pasta do repositório:

```bash
tool/build_package.sh
```

Os arquivos saem em `dist/`: o `tar.gz`, o `.deb` (quando há o `dpkg-deb`) e o `SHA256SUMS`. Para usar um Flutter fora do `PATH`, passe `FLUTTER=/caminho/bin/flutter`. O pacote exige uma glibc pelo menos tão nova quanto a que o executável pede, então compile numa distribuição tão antiga quanto a mais antiga em que ele vai rodar.

### 1.3 Instalar o pacote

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

### 1.4 Primeira abertura

1. Abra o app e espere o download da imagem `dev_tools`, que leva alguns minutos.
2. Espere a base ficar pronta. A base é a `insper-riscv/Platform` com os quatro módulos, guardada em `~/.cache/riscv-tools/base`.

### 1.5 Telas com escalas diferentes

No Wayland, com telas de escalas diferentes (por exemplo 125% numa e 100% na outra), o app desenha sem a GPU para a interface sair no tamanho certo em todas. Se uma tela de outra escala for ligada com o app aberto e a interface aparecer grande ou pequena demais, feche e abra o app.

## 2. Criar um projeto

A criação tem quatro páginas. Use **Próximo** e **Voltar**, ou clique no nome da página.

1. **Início:** dê um nome, escolha a pasta, o alvo e a placa. As etiquetas mostram o que a placa tem. Marque as linguagens (C, C++ e Rust) que quer preparar; cada uma ganha a sua pasta em `software/`.
2. **Core:** escolha a base e as extensões. Vêm marcadas as do padrão da placa.
3. **Memória:** ajuste o barramento de endereços, a memória de inicialização, o tipo, o endereço e o tamanho da ROM e da RAM e as caches. A memória de inicialização vai de 512 B a 128 MB, limitada pela memória interna da FPGA, e começa sempre em zero, a ROM vem depois dela e a RAM depois da ROM. Numa placa, a chave **Bancos A/B na FLASH** vem ligada; desligada, o programa usa a FLASH inteira e o boot salta direto para ele. A chave precisa do Tools 1.55.0 ou mais novo.
4. **Periféricos:** acrescente, ajuste ou remova periféricos (em **Pinos da placa por sinal**, escolha o pino de cada sinal ou deixe o padrão da placa), confira com **Conferir** e clique em **Criar projeto**. **Cancelar** interrompe a operação em andamento.

Ao sair da primeira página o Tools monta um rascunho do projeto numa pasta provisória `.criando-*`, e as outras páginas editam esse rascunho. **Criar projeto** grava as escolhas, gera o hardware e leva o projeto para a pasta escolhida.

Quando a base local fica para trás, a primeira página avisa e oferece **Atualizar a base**.

Fechar a janela também cancela o que estiver em andamento: o app encerra o contêiner e apaga a pasta provisória antes de sair. Se o processo for morto à força, apague à mão a pasta `.criando-*` que sobrar na pasta de projetos e pare o contêiner `platformapp-*` que aparecer em `docker ps`.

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

As abas **Núcleo**, **Memória** e **Periféricos** têm os mesmos formulários da criação. O que eles não cobrem continua editável no bloco **Todos os campos** de cada uma. Projetos no formato antigo mostram a Memória só pelos campos.

Cada memória é de um destes tipos:

| Grupo | Tipo | Instruções | Dados | A placa precisa de |
| :--- | :--- | :---: | :---: | :--- |
| RAM interna do Core | Blocos da FPGA, dentro do Core (sem cache) | sim | sim | nada |
| Memória simulada | Em blocos de RAM, com o atraso de um chip | sim | sim | nada |
| Chips da placa | FLASH NOR | sim | não | chip de FLASH NOR |
| Chips da placa | SDRAM | sim | sim | chip de SDRAM |
| Chips da placa | SRAM | não | sim | chip de SRAM |

A memória simulada também pode ficar nas LUTs da FPGA, e essa opção aparece quando o Tools a oferece.

Ao trocar o tipo, o app ajusta o barramento, o tamanho e o relógio da memória externa. Todo tamanho numa memória externa mostra a capacidade do chip da placa. Confira o tamanho e use **Conferir**.

Com instruções e dados na SDRAM aparece o bloco **Divisão da SDRAM**. Os dados ficam no começo do chip e as instruções no topo. Mude o tamanho de um lado e o outro recebe o resto. Da parte das instruções, o começo que corresponde ao que vem antes delas no mapa, como a BOOT_MEMORY, fica sem uso. Num chip de 64 MB, 4M de instruções e 60M de dados dão um programa de 4M menos a BOOT.

Num projeto de placa, o botão **memória de instruções** acrescenta memórias depois da primeira, e cada uma pode ser removida. Ele exige o Tools 1.57.0 ou mais novo e uma Platform com o `mem_range_decoder`. Os dados continuam numa memória só.

1. Podem ser simuladas, FLASH NOR ou SDRAM, com no máximo uma FLASH NOR e uma SDRAM. A primeira vem colada na BOOT_MEMORY. As seguintes começam onde a anterior termina, ou no endereço escrito, que o Tools pode recusar em **Conferir**.
2. O boot, os bancos A/B e a cache de instruções ficam na primeira. Com uma delas na SDRAM, a cache é obrigatória.
3. Carregar um programa na placa já gravada só escreve a primeira memória, e um programa que passa dela é recusado.
4. Uma memória simulada depois da primeira só muda recompilando a FPGA. A FLASH NOR depois da primeira não é gravada por nenhuma ferramenta.
5. O SDK da aba **Software** ainda exige uma só memória de instruções. Com mais de uma, use a aba **Programas**.

No cartão de vídeo VGA, **Modo de vídeo** lista os modos da placa. Nem todo modo tem um relógio de pixel que o PLL faça com os relógios do projeto, e o Tools recusa os que não têm.

A aba **Programas** compila os programas em C do projeto e os roda no Spike. Nos alvos de simulação e ASIC, **Simular** os roda no hardware.

### 3.1 Projetos ASIC

O alvo ASIC aparece na criação quando a base o oferece e precisa do Tools 1.51.0 ou mais novo na imagem `dev_tools`. Um projeto ASIC não tem placa e ganha a aba **ASIC**, que trabalha sobre o arquivo salvo.

| Ação | O que faz |
| :--- | :--- |
| Gerar projeto ASIC | Escreve o topo, as restrições de tempo, a lista de fontes e o manifesto de macros |
| Conferir netlist | Sintetiza o projeto e mostra o relatório |

O relatório traz os erros, as macros, as caixas-pretas encontradas, os bits sem reset e as células. A conferência é estrutural; rode os programas em **Simular** antes de considerar a netlist verificada.

### 3.2 Aplicação C, C++ ou Rust

Num projeto novo, a aba **Software** cria as aplicações em C, C++ e Rust, cada uma em `software/<c|cpp|rust>`, com o SDK da base (`hardware/Platform/sdk`) e os drivers dos periféricos da plataforma. Depois de **Gerar**, os drivers são atualizados.

1. Na linguagem que quiser, clique em **Criar em C**, **Criar em C++** ou **Criar em Rust**. As marcadas na criação do projeto já vêm criadas.
2. Clique em **Abrir no VS Code** e escolha **Reopen in Container**.
3. Use as tarefas `RV32:`. O guia está em `hardware/Platform/sdk/README.md`.

A aplicação exige um núcleo RV32I, uma região de instruções, uma de dados e as áreas reservadas `stdout`, `tohost` e `fromhost`.

### 3.3 Migrar para outra placa

Num projeto de placa salvo, o botão **Migrar para outra placa**, na barra do editor, cria um projeto novo para outra placa. O original não é alterado. O botão aparece quando o `riscv-tools` da imagem tem o `project migrate`.

1. Escolha a placa nova e a pasta do projeto novo, que não pode existir.
2. Clique em **Analisar**. O app mostra o que vai e as pendências, sem gravar nada.
3. Clique em **Criar o projeto**. Ele abre com a lista **Pendências da migração** na primeira aba.
4. Resolva cada pendência por uma das opções, ou ajuste na aba indicada e salve.

Enquanto houver uma pendência marcada como erro, o hardware não é gerado.

## 4. Projetos antigos

Projetos criados por versões anteriores, com a pasta `Insper-RISC-V/`, continuam abrindo para conferir, editar e gerar. Neles o Tools não deriva endereços nem interrupções a partir de uma alteração, então ajuste o que decorrer dela à mão.

Neles a aba **Software** só atualiza os drivers de uma aplicação C ou Rust que já exista, com o SDK instalado no próprio checkout.

## 5. Compilar a FPGA e gravar a placa

Compilar o hardware e programar a placa requer o Quartus no computador.

1. Instale o Quartus Prime Lite em `/opt/altera_lite`. Para outro lugar ou outra versão, defina `QUARTUS_ROOT` e `QUARTUS_VERSION` antes de abrir o app.
2. Num projeto de placa, salve ou gere as alterações e abra a aba **Programas**.
3. Clique em **Compilar a FPGA**. Ao terminar, o app mostra a ocupação da lógica e se o tempo fechou.
4. Para gravar, ligue a placa pelo cabo USB-Blaster e compile um programa com o botão **Compilar**.
5. Escolha o programa e clique em **Gravar a placa**. O app pergunta antes, compila a FPGA com o programa embutido e grava. Se outra pessoa estiver com a placa neste computador, ele espera a vez.
6. Com a placa já gravada, **Conferir na placa** carrega o programa escolhido e confere o resultado, sem compilar a FPGA.

A gravação exige a imagem `dev_tools` com o Tools 1.52.0 ou mais novo.

## 6. Desenvolvimento

Para testar o app com outra imagem do Tools, montada no computador, abra-o com `PLATFORMAPP_TOOLS_IMAGE=nome:etiqueta`. O app usa essa imagem e não a baixa.

Os comandos de verificação estão no [guia de contribuição](CONTRIBUTING.md).

## 7. Licença

O repositório é distribuído sob a [Apache License, Version 2.0](LICENSE).
