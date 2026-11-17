# PlatformApp

Interface visual (Flutter, Linux) para criar e editar o `platform.yaml` de um projeto do Insper-RISC-V.

## O que faz

- **Criar projeto:** chama `riscv-tools new-project` com a placa, o perfil, ROM, RAM e caches escolhidos.
- **Abrir projeto:** lê o `project.yaml` da pasta e abre o `platform.yaml` da plataforma.
- **Editar:** placa (só leitura), perfil e extras do núcleo, regiões e palavras reservadas do mapa de memória, periféricos, caches e relógios.
- **Conferir e gerar:** chama `riscv-tools board generate` (com `--check` para conferir).

O app não valida o mapa por conta própria: toda regra vem do Tools. As edições mudam só as linhas do `platform.yaml` que o app conhece, e os comentários do arquivo ficam.

## Uso

1. Em Configurações, informe o checkout do Insper-RISC-V e o comando do Tools (`riscv-tools`, ou o `docker run ... riscv-tools`).
2. Crie ou abra um projeto.

## Desenvolvimento

```bash
flutter pub get
flutter analyze
flutter test
flutter run -d linux
```
