# Flutteryx (pacote Dart `flutterloom`)

Editor visual offline para Windows (Flutter desktop) que edita projetos Flutter
por edições cirúrgicas no código. Veja README.md, DECISIONS.md e REPORT.md.

## Regras obrigatórias para IAs

Leia e siga sempre [AGENTS.md](AGENTS.md) (vale para qualquer IA):

@AGENTS.md

## Design — obrigatório

Toda tela, diálogo, aba ou função nova segue **DESIGN.md** (redesign
"Menu DeviceDoc", 26/10/2026):

- Há tema escuro e claro (troca só nas Configurações). Leia as cores sempre por
  `LoomColors.of(context)` para funcionar nos dois.
- Use os tokens de `lib/app/theme.dart` (`Loom.*`, `LoomColors.of(context)`) e
  os componentes de `lib/app/ui_kit.dart` (`Segmented`, `SectionLabel`,
  `ListDot`, `LoomCard`, `StatusDot`, `KbdHint`…). Não crie cores soltas.
- Cinzas quase pretos; **um único acento** ciano (`Loom.accent`) só para
  seleção/foco/links/valores; verde/âmbar/vermelho só para status.
- Botão principal claro (`FilledButton`), secundário com borda
  (`OutlinedButton`), terciário texto simples ("+ Adicionar …") com `AddLink`;
  tudo que é clicável mostra o fundo de hover (AGENTS.md regra 25).
- Ícones neutros; listas com pontos (círculo = página, quadrado = componente).
- Ícones: só **Tabler outline** (`LoomIcons` em `lib/app/icons.dart` ou
  `TablerIcons.*`), mesmo significado = mesmo ícone; nada de `Icons.*` do
  Material nas telas do editor (veja DESIGN.md › Icons e AGENTS.md regra 22).
- Página com seções (Configurações, Configurações do app, Dados, Versões…):
  `SideNavLayout` + `SectionPageHeader` (DESIGN.md › Pages with sections,
  AGENTS.md regra 21).
- Painel lateral (Construir, inspetor, qualquer novo): barra compacta com
  `Segmented` de ícones (nome só na aba ativa), botões de ícone e `+` preenchido,
  divisor fino com o que está aberto, propriedades por categoria (toda
  `Section` do inspetor tem `tab`) (DESIGN.md › Side panels, AGENTS.md regra 23).
- Animações: só o conjunto `LoomMotion` (estado 120 ms, troca de aba com
  `TabFade` 160 ms, balão 150/100 ms) (DESIGN.md › Motion, AGENTS.md regra 24).
- Cabeçalhos de seção em MAIÚSCULAS 11px (`sectionHeaderStyle`); caminhos,
  classes, tamanhos e contagens em mono (`monoStyle`).
- Logo: regenere com `python tool/make_icon.py` se mudar as cores.

## Regras do projeto

- Textos da interface escritos em português (pt-BR) dentro de `tr('…')` /
  `trf('… {0}', [x])` (`lib/app/i18n.dart`); o texto em português é a chave e a
  tradução em inglês vai em `lib/app/i18n_en.dart`. Inglês é o padrão (pt só se o
  Windows estiver em português; dá para trocar em Configurações › Idioma).
  `test/i18n_test.dart` falha se faltar tradução; `dart run tool/i18n_keys.dart`
  lista as que faltam. Textos reutilizados ficam em `lib/app/strings.dart`.
  Código e comentários em inglês.
- **FlutterFlow só em projeto FlutterFlow**: textos da interface, arquivos gerados
  no projeto do usuário (guia de IA, comentários, modelos) e padrões usam as
  convenções do Flutteryx. Cite o FlutterFlow ou use os padrões dele apenas
  quando o projeto aberto vier dele (`isFlutterFlowProject`).
- Guia para IA (`lib/core/project/ai_guide.dart`) e `flutteryx-check`
  (`lib/core/check/project_check.dart`, `bin/flutteryx_check.dart`): ao mudar o
  que o parser/editor entende ou um modelo de página/componente/ação, atualize o
  guia e o verificador juntos.
- Formatação: `dart format` (page_width 100, em analysis_options.yaml).
- Antes de `flutter build windows`, feche o app: `taskkill //IM flutteryx.exe //F`.
- Nunca altere projetos reais do usuário: teste em cópias temporárias ou nas
  fixtures de `test/fixtures`.
- Verificação em cada tarefa: `flutter analyze` limpo e só os testes ligados ao que
  mudou (`flutter test test/<arquivo>_test.dart`). A suíte completa
  (`flutter test --exclude-tags "cli,perf,screenshot"`) roda só quando o usuário
  pedir para preparar a atualização (AGENTS.md regra 10). Capturas visuais:
  `flutter test test/screenshot_test.dart --tags screenshot`
  (env `LOOM_SHOTS`, `LOOM_SHOT_PROJECT`, `LOOM_SHOT_CLASS`, `LOOM_SHOT_VIEWS`).
