# Editar um projeto

🌐 [Português](edit-project.md) · [English](../en/edit-project.md)

Os nomes em negrito são os rótulos da tela. O Tools é o `riscv-tools`, que gera, confere e grava os arquivos. O `platform.yaml` é o arquivo que descreve o hardware do projeto, chamado aqui de plataforma.

## 1. Ações

| Ação | O que faz |
| :--- | :--- |
| **Conferir** | Valida a plataforma, ou as alterações pendentes, sem gravar |
| **Salvar** | Grava as alterações, mantendo os comentários do arquivo |
| **Gerar** | Grava e gera o hardware |
| **Descartar** | Volta ao que está no arquivo |
| **Reler** | Lê o arquivo de novo |

Se o Tools encontra um erro, nada é gravado e os achados aparecem na parte de baixo da tela.

## 2. Abas

| Aba | O que mostra |
| :--- | :--- |
| **Visão geral** | O painel do projeto (seção 3) |
| **Núcleo** | A base, as extensões, o perfil RISC-V e os parâmetros, no mesmo formulário da criação |
| **Memória** | As memórias, no mesmo formulário da criação |
| **Periféricos** | Os periféricos e o console, no mesmo formulário da criação |
| **Outros** | Os ajustes que nenhuma outra aba cobre, em cartões (seção 2.1) |
| **Diagrama** | Os diagramas do sistema e do núcleo (seção 4) |
| **Programas** | Compilar, rodar e simular os [programas](programs-and-board.md), e a FPGA numa placa |
| **Software** | As [aplicações em C, C++ e Rust](programs-and-board.md) |
| **ASIC** | A geração e a conferência da netlist, só no [alvo ASIC](asic-and-migration.md) |

O que os formulários de **Núcleo**, **Memória** e **Periféricos** não cobrem continua editável no bloco **Todos os campos** de cada uma. Projetos no formato antigo mostram a Memória só pelos campos.

### 2.1. Aba Outros

| Cartão | Conteúdo |
| :--- | :--- |
| Projeto | Nome, placa usada ao gerar e placas do projeto |
| Relógios | Frequência e fase de cada relógio |
| Comportamento | Console e acesso estrito aos periféricos |
| Interrupções | Contagem do timer, prioridade do PLIC e linhas ligadas a ele |
| Vídeo | Tamanho da imagem e formato do pixel |

Os caminhos que o Tools lê e escreve ficam em **Arquivos gerados**. O bloco **Avançado: todos os campos** edita, acrescenta e apaga qualquer campo, e vem aberto quando há um campo que os cartões não mostram.

## 3. Visão geral

A aba mostra o projeto em cartões, sem formulário.

| Cartão | Conteúdo |
| :--- | :--- |
| Resumo do projeto | Nome, alvo, placa, caminho do `platform.yaml`, alterações não salvas e a última conferência da sessão |
| Núcleo | A base, as extensões ligadas, as disponíveis e desligadas e o perfil formado |
| Mapa de memória | Os blocos em ordem de endereço, com início e fim de cada um, e os buracos entre eles |
| Janelas de periféricos | O endereço de início e o tamanho de cada janela |
| Recursos da placa | A família, o dispositivo e as notas da placa |
| Pinos da placa | Nome, pino, direção e se o pino foi conferido, com busca |

O cartão de resumo tem o botão **Conferir agora**, e os botões **Editar** levam à aba do assunto. Num projeto migrado, a lista **Pendências da migração** aparece no alto.

## 4. Diagrama

A aba traz três itens.

| Item | O que mostra |
| :--- | :--- |
| **Sistema (do arquivo salvo)** | O diagrama do sistema |
| **Núcleo** | O diagrama do processador, que acompanha as extensões que estão na tela |
| Legenda | Uma linha por extensão ligada, com o que ela acrescenta (`+`) e o que ela muda (`~`) |

Cada diagrama abre ajustado à área, para ser visto inteiro, e o zoom vai de 0,1x a 3x.

| Gesto ou botão | Efeito |
| :--- | :--- |
| Roda do mouse | Rola a página |
| Ctrl e roda | Muda o zoom em torno do cursor |
| **Aumentar** e **Diminuir** | Mudam o zoom em 25% por clique, em torno do centro |
| **Ajustar à área** | Mostra o desenho inteiro de novo |
| Arrastar | Move o desenho |

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
