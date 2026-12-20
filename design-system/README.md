# Sistema de design do Flutteryx

Cópia local do sistema de design do Flutteryx, publicado no Claude como
"Flutteryx": https://claude.ai/artifact/TdSYwZhrpQsdG5mNSw1RZ4

- `project/README.md`: o guia (princípios, cores, tipografia, forma, layout).
- `project/tokens.json`: as cores dos temas escuro e claro, a tipografia, os
  espaços, os raios e as medidas, com os valores de `lib/app/theme.dart`.
- `project/components/`: guias e prévias (HTML) dos componentes de
  `lib/app/ui_kit.dart`.
- `project/assets/Screens/`: capturas reais do app (`test/screenshot_test.dart`).
- `project/assets/Logos/`: o ícone (`tool/make_icon.py`).

Se o tema do app mudar, atualize o `tokens.json` daqui e publique de novo no
mesmo link. A fonte da verdade continua sendo `lib/app/theme.dart` e o
`DESIGN.md`.
