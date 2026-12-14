# Instalação

🌐 [Português](install.md) · [English](../en/install.md)

O PlatformApp roda o `riscv-tools`, chamado aqui de Tools, dentro da imagem Docker `dev_tools`. A base é o repositório `insper-riscv/Platform` com os seus quatro módulos.

## 1. Requisitos

1. Linux x86_64 com glibc 2.34 ou mais nova e GTK 3.
2. Docker, e o seu usuário com permissão para rodar contêineres (`docker run hello-world` funciona sem `sudo`).
3. Acesso à internet na primeira abertura, para baixar a imagem `dev_tools` e a base.
4. A imagem `dev_tools` com o Tools 1.49.0 ou mais novo.

Com uma imagem mais antiga o app avisa e não segue. Os recursos que o comando `describe` da imagem não informa ficam escondidos.

## 2. Gerar o pacote

Numa máquina com o Flutter 3.50, na pasta do repositório:

```bash
tool/build_package.sh
```

Os arquivos saem em `dist/`: o `tar.gz`, o `.deb` (quando há o `dpkg-deb`) e o `SHA256SUMS`. Para usar um Flutter fora do `PATH`, passe `FLUTTER=/caminho/bin/flutter`.

O pacote exige uma glibc pelo menos tão nova quanto a que o executável pede. Compile numa distribuição tão antiga quanto a mais antiga em que ele vai rodar.

## 3. Instalar o pacote

Confira o que recebeu, na pasta dos arquivos:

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

## 4. Primeira abertura

1. Abra o app e espere o download da imagem `dev_tools`, que leva alguns minutos.
2. Espere a base ficar pronta. Ela fica guardada em `~/.cache/riscv-tools/base`.

## 5. Telas com escalas diferentes

No Wayland, as telas podem ter escalas diferentes (por exemplo 125% numa e 100% na outra). Nesse caso o app desenha sem a GPU, para a interface sair no tamanho certo em todas.

Se uma tela de outra escala for ligada com o app aberto e a interface aparecer grande ou pequena demais, feche e abra o app.

---

Copyright 2026 Insper. Licenciado sob a [Apache License, Version 2.0](../../LICENSE).
