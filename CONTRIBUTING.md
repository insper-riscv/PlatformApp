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

Os quatro comandos precisam terminar sem erro.

## 3. Testes

Um teste não lê arquivos de fora do repositório. Os dados do Insper-RISC-V que ele precisa ficam em `test/fixtures/`, e um dado ausente faz o teste falhar. Um teste que depende de um serviço ausente na máquina é marcado como pulado.

## 4. Pull Requests

1. Um assunto por PR, sempre para a `main`.
2. A descrição diz o que muda, o que foi verificado e o que não foi.
3. Commits assinados.

## 5. Licença

As contribuições são distribuídas sob a Apache 2.0, a licença do arquivo `LICENSE`.
