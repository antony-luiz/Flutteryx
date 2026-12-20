# Flutteryx

Editor visual **no-code, local e offline, para Windows**, que abre **projetos Flutter comuns** (inclusive os exportados do FlutterFlow) de uma pasta do seu computador. Tudo o que você faz clicando, arrastando e preenchendo campos vira **código Dart real e limpo**, gravado nos próprios arquivos do projeto. O projeto continua abrindo normalmente no VS Code / Android Studio.

> **O código-fonte é a única fonte da verdade.** Não existe arquivo de projeto paralelo: o Flutteryx lê os `.dart`, mostra como árvore visual e cada edição vira uma alteração cirúrgica no texto do arquivo.

![Editor](screenshots/editor_messy_app.png)

| Tela inicial | Visão de código |
|---|---|
| ![Tela inicial](screenshots/home.png) | ![Código](screenshots/editor_code.png) |

<sub>Capturas geradas por `flutter test test/screenshot_test.dart` (renderização de teste: sombras aparecem como contornos pretos).</sub>

## Requisitos

- Windows 10/11 x64.
- Flutter SDK (testado com Flutter 3.47.9 / Dart 3.13.7) no `PATH`, em `FLUTTER_ROOT` ou indicado nas Configurações.
- Para compilar o Flutteryx para Windows: Visual Studio 2022 com "Desenvolvimento para desktop com C++".

## Como rodar

```bash
flutter pub get
flutter run -d windows
```

## Como compilar

```bash
flutter build windows --release
```

O executável fica em `build\windows\x64\runner\Release\flutteryx.exe` (distribua a pasta `Release` inteira).

Instalador (requer [Inno Setup 6](https://jrsoftware.org/isinfo.php)); compila o release e gera
`build\installer\Flutteryx-Setup-<versão>.exe` (`-SkipBuild` reaproveita o build atual):

```bash
powershell -File tool\build_installer.ps1
```

## Testes

```bash
flutter analyze
flutter test --exclude-tags "slow,cli,perf,screenshot"
flutter test
```

| Tag | O que faz | Tempo |
|---|---|---|
| (sem tag) | parser, codecs, operações de edição, ações, controller | ~10 s |
| `slow` | aplica cada operação numa cópia temporária das fixtures e roda `flutter analyze`; fluxo completo de edição pela UI | ~4 min |
| `cli` | `flutter run -d windows` real numa fixture: hot reload, hot restart, parar, sem processos órfãos | ~3–6 min |
| `perf` | medições de parse/edição/canvas num arquivo de 2.000 linhas (modo debug) | ~10 s |
| `screenshot` | gera PNGs das telas em `build/screenshots` (usa as fontes do Windows) | ~10 s |

Benchmark em modo **release** (o número que vale para o requisito de desempenho):

```bash
flutter build windows --release -t tool/bench_main.dart
build\windows\x64\runner\Release\flutteryx.exe
```

> Atenção: o comando acima substitui o `flutteryx.exe` da pasta Release pelo benchmark. Rode `flutter build windows --release` de novo depois.

Tempo de inicialização a frio do build release:

```bash
powershell -File tool/measure_startup.ps1 -Runs 5
```

## Usando

1. **Tela inicial:** escolha a pasta raiz dos seus projetos (ela é escaneada até 3 níveis), ou use **Abrir pasta…** / **Novo projeto** (`flutter create`).
2. **Editor:**
   - **Esquerda:** *Páginas* (classes com `Scaffold`; demais widgets em *Componentes*), *Árvore* do widget atual e *Adicionar* (paleta).
   - **Centro:** canvas com prévia instantânea (celular, tablet, desktop ou tamanho personalizado). Roda do mouse rola a página; clique seleciona, duplo clique num `Text` edita no lugar, arraste da paleta ou da árvore para inserir/mover.
   - **Direita:** propriedades por seção (Layout, Estilo, Texto, Ações) e o botão `</>` para ver o código.
   - **Embaixo:** console (Saída / Problemas).
3. **Ações:** selecione um widget → *Adicionar ação* → gatilho (clique, duplo clique, clique longo) → passos (navegar, voltar, SnackBar, diálogo, abrir URL, imprimir, código). Widgets sem `onTap` são envolvidos automaticamente em `InkWell`/`GestureDetector`. Atalhos de teclado da página ficam na seção *Atalhos de teclado da página* (selecione a raiz da página).
4. **Salvar:** `Ctrl+S`. Antes da primeira gravação de cada arquivo na sessão, o original é copiado para `%APPDATA%\Flutteryx\backups\<projeto>-<hash>\<data-hora>\` (são mantidas as 20 últimas sessões). Nada é criado dentro do seu projeto.
5. **Rodar de verdade:** escolha o dispositivo e clique ▶ (`F5`). Com o app rodando, cada salvamento faz hot reload automático.

## Atalhos do editor

| Atalho | Ação |
|---|---|
| `Ctrl+S` | Salvar |
| `Ctrl+Z` / `Ctrl+Y` / `Ctrl+Shift+Z` | Desfazer / refazer |
| `Delete` | Remover widget |
| `Ctrl+D` | Duplicar |
| `Ctrl+C` / `Ctrl+X` / `Ctrl+V` | Copiar / recortar / colar widget |
| `Ctrl+↑` / `Ctrl+↓` | Mover entre irmãos |
| `Esc` | Selecionar o pai (de novo: limpar seleção) |
| `F2` | Editar texto no canvas |
| `Ctrl+Shift+W` | Envolver com… |
| `Ctrl+K` | Inserir widget pelo nome |
| `Ctrl+P` | Buscar página ou widget |
| `F5` / `Shift+F5` | Rodar / parar |
| `Ctrl+R` / `Ctrl+Shift+R` | Hot reload / hot restart |
| `Ctrl+0` | Ajustar zoom |
| `Ctrl+scroll` | Zoom no canvas |
| `Espaço+arrastar` ou botão do meio | Mover o canvas |
| `Ctrl+/` | Lista de atalhos |

## Estrutura do código

```
lib/
  app/            tema, strings pt-BR (app/strings.dart), app raiz
  core/
    model/        LoomNode (árvore visual), LoomExpr (valores Dart)
    parser/       Dart → LoomNode (package:analyzer, parseString)
    schema/       registro único: widget → slots, propriedades, template
    codec/        avaliar valores Dart (cores, EdgeInsets, TextStyle…) e escrevê-los
    edits/        operações puras (fonte, alvo, parâmetros) → fonte nova; const; formatação; ações
    preview/      interpretador LoomNode → widgets reais do canvas
    project/      scanner de pastas, pubspec, configurações
    flutter_cli/  SDK, flutter run / build / devices, logs
    history/      desfazer/refazer por snapshots
    backup/       backups antes de gravar
  features/       home, editor, tree, canvas, properties, palette, actions, console, settings
test/
  fixtures/       3 projetos Flutter de exemplo (contador, 3 páginas, "bagunçado")
tool/             benchmark release e medição de inicialização
installer/        script do Inno Setup
```

Decisões de projeto: [DECISIONS.md](../DECISIONS.md). Estado atual, medições e pendências: [REPORT.md](../REPORT.md).

## App State

Projetos exportados do FlutterFlow continuam com o `FFAppState` deles (o Flutteryx lê e edita esse formato sem convertê-lo, para o projeto continuar compatível com o FlutterFlow). Projetos criados no Flutteryx, ou qualquer projeto Flutter sem App State, podem ativar o **`AppState` próprio** (aba App State › "Ativar App State", ou a opção no "Novo projeto"): `lib/app_state.dart` com uma classe `ChangeNotifier`, sem pacotes extras. Ler: `AppState().nome`; mudar: `AppState().nome = 'x'; AppState().update(() {});`. As páginas que usam o App State recebem `AppState.watch(context);` automaticamente para redesenhar.

## Créditos

Criado por **Antony Luiz** — [antonyluiz.dev](https://antonyluiz.dev). Os créditos também aparecem no app, em Configurações › Sobre.

## Licença

Código aberto sob a licença MIT: veja [LICENSE](../LICENSE). Pode usar, mudar e distribuir, mantendo o aviso de copyright.

## Marcas e licenças

Flutteryx é um produto independente, sem afiliação, patrocínio ou aprovação da FlutterFlow, Inc. ou do Google LLC. "FlutterFlow" é marca dos seus titulares e "Flutter" é marca do Google LLC; os nomes aparecem só para indicar compatibilidade. As licenças dos pacotes usados (Flutter, analyzer, Riverpod, Material Icons, Font Awesome Free etc.) ficam em Configurações › "Sobre e licenças".
