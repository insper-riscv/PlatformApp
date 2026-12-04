# Como contribuir

## 1. Ambiente

Linux com Flutter **3.50** (Dart 3.14). Para usar o app, e não só para desenvolvê-lo, também é preciso Docker.

## 2. Antes de abrir um PR

```bash
flutter pub get
flutter analyze
flutter test
flutter build linux --release
```

Os quatro comandos precisam terminar sem erro. O workflow `ci` os roda em todo Pull Request, na imagem `ci-flutter` da Infra, e guarda os pacotes gerados.

## 3. Testes

Um teste não lê arquivos de fora do repositório, e um dado ausente faz o teste falhar. Um teste que depende de um serviço ausente na máquina é marcado como pulado.

As respostas do Tools usadas nos testes ficam em `test/fixtures/api/` e são geradas pelo Tools de verdade, nunca escritas à mão:

```bash
tool/generate_fixtures.sh /caminho/Tools /caminho/Insper-RISC-V
```

As respostas do alvo ASIC (`asic_*.json`) saem de outro script, que vale o commit em `HEAD` de cada repositório. A `Memory` e os `Peripherals` são opcionais e se sobrepõem aos módulos que a `Platform` fixa:

```bash
tool/generate_asic_fixtures.sh /caminho/Tools /caminho/Platform /caminho/Memory /caminho/Peripherals
```

Os testes de ponta a ponta criam projetos com o Docker e a rede. O `e2e_scenarios_test.dart` aplica, gera e confere os projetos que as páginas montam, e leva dezenas de minutos:

```bash
PAPP_E2E=1 flutter test test/e2e_test.dart test/e2e_scenarios_test.dart
```

Para um Tools ou uma Platform ainda não publicados, use `PLATFORMAPP_TOOLS_IMAGE=nome:etiqueta` e `PAPP_E2E_BASE=/caminho/Platform`.

O app não repete regra de plataforma em Dart. O que depende de placa, alvo ou perfil vem do `describe`, e quem confere é o Tools.

## 4. Pull Requests

1. Um assunto por PR, sempre para a `main`.
2. A descrição diz o que muda, o que foi verificado e o que não foi.
3. Commits assinados.

## 5. Licença

As contribuições são distribuídas sob a Apache 2.0, a licença do arquivo `LICENSE`.
