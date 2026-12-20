# FlutterLoom — prompt de execução autônoma

## 0. Regras de execução (leia primeiro — valem pra sessão inteira)

Você vai trabalhar sozinho por várias horas, de madrugada. Ninguém vai responder.

1. **Não faça perguntas nem peça confirmação.** Na dúvida, escolha a opção mais razoável, registre em `DECISIONS.md` (decisão + motivo + alternativa descartada) e siga.
2. **Não pare até cumprir a Definição de Pronto (seção 9)** ou esgotar o que é viável. Terminou uma fase, comece a próxima na hora.
3. **Se travar** num problema depois de ~3 abordagens diferentes: faça uma versão simplificada que funcione, registre em `REPORT.md > Pendências` e avance. Nunca fique em loop no mesmo erro.
4. **Dúvidas que só o usuário pode responder** vão para `REPORT.md > Perguntas para o Antony`, junto com a decisão provisória que você tomou. No final, não no meio.
5. **Segurança:** trabalhe só dentro da pasta deste projeto. Nunca apague, mova ou modifique projetos Flutter reais do usuário; para testar, use fixtures próprias em `test/fixtures/` ou cópias em pasta temporária. Nada de `rm -rf` fora da pasta do projeto, nada de instalação global além do que o `pub` baixa.
6. **Git:** `git init` no começo; commit ao fim de cada fase/feature com mensagem clara (`feat: ...`, `fix: ...`, `test: ...`). Nunca reescreva histórico.
7. **Idioma:** interface do app em português do Brasil (strings centralizadas num arquivo, pra facilitar tradução depois); código, classes e comentários em inglês; `README.md`, `REPORT.md` e `DECISIONS.md` em português.

---

## 1. O que é o FlutterLoom

Um editor visual **no-code, local e offline, para Windows**, no estilo do FlutterFlow — mas em vez de projetos na nuvem, ele abre **projetos Flutter comuns que já existem numa pasta do computador** e deixa editar visual e comportamento clicando, arrastando e preenchendo campos. Tudo que o usuário faz vira **código Dart real e limpo**, gravado nos próprios arquivos do projeto. O projeto continua abrindo normalmente no VS Code / Android Studio.

**Princípio central: o código-fonte é a única fonte da verdade.** Não existe arquivo de projeto paralelo. O FlutterLoom lê os `.dart`, mostra como árvore visual, e cada edição vira uma alteração cirúrgica no texto do arquivo.

Usuário: desenvolvedor freelancer que faz apps e sites em Flutter e quer a agilidade do FlutterFlow sem perder o controle do código. O app precisa ser **rápido, leve e bem otimizado**.

---

## 2. Stack (já decidido — não reavalie)

- Editor feito em **Flutter desktop (Windows)**, Material 3, tema escuro por padrão.
- `package:analyzer` para ler o Dart: `parseString` para o parse rápido (sem resolver tipos); resolução completa (renomear, achar referências) via `AnalysisContextCollection` apontando para o `dart-sdk` dentro do Flutter SDK. Tudo pesado roda em `Isolate`.
- `package:dart_style` para formatar (versão compatível com a do analyzer).
- `flutter_riverpod` para estado.
- `window_manager` (barra de título própria, tamanho mínimo 1200×720), `file_picker` (escolher pasta), `path`, `path_provider`, `collection`.
- Realce de sintaxe: `re_highlight` ou `flutter_highlight` (o que funcionar melhor com Dart).
- Color picker: um próprio simples (HSV + hex + paleta Material) ou `flex_color_picker`.
- Configurações e projetos recentes: JSON em `%APPDATA%\FlutterLoom\settings.json`.
- Use as versões estáveis mais recentes que resolvam juntas no `pub get`. Evite dependência desnecessária: cada pacote a mais pesa no executável e no startup.

---

## 3. Identidade visual

- **Nome:** FlutterLoom ("loom" = tear: o app "tece" widgets).
- **Ícone:** arquivos em `./branding/`: `flutterloom_icon.svg`, `flutterloom_icon_1024.png`, `flutterloom_icon_256.png`, `flutterloom.ico`.
  - Copie `flutterloom.ico` para `windows/runner/resources/app_icon.ico`.
  - Use o PNG/SVG como logo na tela inicial e na barra de título (copie para `assets/branding/`).
  - Se `branding/` não existir, recrie o SVG do **Apêndice A** e gere PNG e ICO (16, 24, 32, 48, 64, 128, 256) a partir dele.
- **Paleta** (tirada do ícone): ciano `#22D3EE`, azul `#2563EB`, violeta `#818CF8`, rosa `#F472B6`. Fundo `#0B1222`, superfícies `#111827` / `#161E2E`, bordas `#243049`, texto `#E5E7EB` / secundário `#94A3B8`. Seleção no canvas: contorno ciano sólido; hover: violeta tracejado.
- Título da janela: `FlutterLoom — <nome do projeto>`.
- Visual limpo e denso como ferramenta profissional (pense em FlutterFlow / Figma): ícones pequenos, tipografia 12–13 px nos painéis, espaçamento consistente, sem cara de app genérico.

---

## 4. Arquitetura

```
lib/
  main.dart
  app/            tema, strings pt-BR, atalhos globais
  core/
    project/      scanner de pasta, modelo de projeto, leitura do pubspec
    model/        LoomNode, LoomProp, slots, ids estáveis
    parser/       Dart -> árvore LoomNode (analyzer, em isolate)
    edits/        operações puras: (source, alvo, params) -> source novo
    schema/       registro dos widgets suportados e suas propriedades
    codec/        ler/escrever valores Dart (Color, EdgeInsets, TextStyle...)
    preview/      interpretador LoomNode -> Widget real (canvas)
    flutter_cli/  processos flutter (run, reload, build, pub get) + logs
    history/      desfazer/refazer
    backup/       backups antes de gravar
  features/
    home/ editor/ tree/ canvas/ properties/ palette/ actions/ console/ settings/
test/
  fixtures/       projetos Flutter de exemplo (você cria)
```

### 4.1 Modelo
`LoomNode` = um nó da árvore visual:
- `id` estável (a seleção precisa sobreviver a edições e reparse).
- `kind`: `widget` (construtor conhecido), `customWidget` (classe do próprio projeto), `helperCall` (ex.: `_buildHeader()`), `conditional` (`if` em lista, ternário), `loop` (`for` em lista, `.map(...)`), `opaque` (qualquer expressão não entendida).
- `type` (ex.: `Container`), `props` (nome → trecho fonte + valor decodificado, ou "expressão" se não for literal), `slots` (`child`, `children`, `body`, `appBar`, `title`, `leading`, `actions`, `floatingActionButton`, `bottomNavigationBar`, `drawer`…), `range` (offset/length no arquivo).

### 4.2 Regras de ouro da edição de código
1. **Nunca destrua código que não entende.** Nós `opaque` aparecem como bloco "</> código" com o trecho; podem ser movidos, removidos ou editados como texto, mas o editor nunca reescreve o conteúdo deles por conta própria.
2. **Edição cirúrgica:** cada operação gera edições mínimas sobre o texto original. Fora do trecho editado, o arquivo fica **byte a byte idêntico**.
3. **Formatação:** se o arquivo já estava formatado (`format(src) == src`), formate o arquivo inteiro após a edição; se não estava, insira com indentação coerente e não reformate o resto.
4. **const:** se a edição colocar valor não-const dentro de expressão `const`, remova o `const` mais próximo que ficou inválido. Preserve `const` onde continua válido. Widgets novos com tudo literal entram como `const`.
5. **Imports:** se a operação precisar de import (página de outro arquivo, `package:flutter/services.dart` para atalhos), adicione sem duplicar.
6. **Valores não literais** (`Theme.of(context).primaryColor`, variáveis, chamadas) aparecem no painel como "expressão", com campo de código; o usuário pode trocar por valor fixo ou manter.
7. **Container:** `color` e `decoration` não coexistem — ao setar raio/borda/sombra num Container que tem `color`, mova a cor para dentro do `BoxDecoration`.
8. Após gravar, analise o arquivo; se a edição gerou erro de compilação, mostre no painel Problemas com botão "Desfazer".

### 4.3 Preview — dois modos
- **Canvas instantâneo (padrão):** interpreta a árvore `LoomNode` em widgets Flutter reais dentro do editor, numa moldura de dispositivo (celular 390×844, tablet 820×1180, desktop 1440×900, personalizado). Atualiza em < 50 ms após cada edição. Widget não suportado vira caixa tracejada com o nome. `customWidget` simples (StatelessWidget do projeto com build parseável e parâmetros literais) deve ser expandido; senão, placeholder. Tente ler o tema do `MaterialApp` (`colorSchemeSeed` / `colorScheme` / `theme`) pra prévia ficar fiel; senão, M3 padrão. Indique discretamente que é prévia aproximada.
- **Rodar de verdade:** botão ▶ executa o app real (`flutter run`) no dispositivo escolhido (Windows, Chrome, web-server, Android conectado — lista de `flutter devices --machine`). Salvou com o app rodando → hot reload automático.

### 4.4 Processos Flutter no Windows
- Localize o SDK: configuração do usuário → `FLUTTER_ROOT` → `where flutter`. Se não achar, aviso com campo pra indicar o caminho, sem travar o resto do app.
- `flutter` é `.bat`: `Process.start` com lista de argumentos e `runInShell: true`. Caminhos com espaço e acento (ex.: `C:\Users\Antônio\Meus Projetos\...`) têm que funcionar.
- Hot reload / restart: escreva `r` / `R` no stdin do `flutter run`.
- Parar: `q` no stdin; se não encerrar em 3 s, `taskkill /PID <pid> /T /F` (mata a árvore inteira, senão sobram processos dart). Ao fechar o FlutterLoom, encerre todos os processos filhos.
- Logs em streaming no console, cores para erro/aviso, e `arquivo.dart:linha` clicável (seleciona o widget ou abre a visão de código).

---

## 5. Escopo do MVP

### 5.1 Tela inicial — projetos
- Escolher pasta raiz (padrão salvo nas configurações). Escanear subpastas (até 3 níveis, em isolate) procurando `pubspec.yaml` com `flutter: sdk: flutter`. Ignorar `build/`, `.dart_tool/`, `android/`, `ios/`, `windows/`, `linux/`, `macos/`, `web/`, `node_modules/`, `.git/`.
- Cards com nome, caminho, última modificação e plataformas detectadas. Busca. Recentes no topo. Botão "Abrir pasta…" para projeto avulso.
- "Novo projeto" via `flutter create` (nome + pasta).

### 5.2 Editor — layout estilo FlutterFlow
- **Barra superior:** logo, nome do projeto, seletor de página, seletor de dispositivo, zoom, indicador de não salvo, [Salvar] [▶ Rodar ▾ dispositivo] [⟳ Hot reload] [⟲ Restart] [■ Parar] [Build ▾].
- **Esquerda (abas):** Páginas · Árvore · Adicionar widget.
- **Centro:** canvas com zoom (Ctrl+scroll), pan (Espaço+arrastar ou botão do meio), contorno de seleção com etiqueta do tipo, contorno de hover, indicadores de onde vai cair ao arrastar.
- **Direita:** Propriedades em seções recolhíveis (Layout · Estilo · Texto · Ações) + botão "</>" para ver o código do widget selecionado.
- **Inferior (recolhível):** Console (Saída · Problemas).
- Painéis redimensionáveis, tamanhos lembrados.

### 5.3 Páginas
- Detectar páginas: classes `StatelessWidget` / `StatefulWidget` (no caso stateful, o `build` do `State`) em `lib/` cujo build retorna ou contém `Scaffold`. Demais classes widget ficam em "Componentes".
- Criar página (`lib/pages/<nome>_page.dart` com Scaffold + AppBar), renomear (classe e arquivo, atualizando imports e referências que o analyzer encontrar), excluir (com confirmação).
- Definir página inicial (`home:` do MaterialApp) quando for simples de alterar.

### 5.4 Árvore de widgets
- Sincronizada com o canvas (seleciona num, seleciona no outro, rola até o item).
- Arrastar para reordenar e mover entre pais, respeitando slots (`child` aceita 1, `children` aceita N).
- Menu de contexto: **Envolver com…** (Padding, Center, Align, Container, SizedBox, Expanded, Flexible, GestureDetector, InkWell, SingleChildScrollView, Row, Column, Stack, Card, Visibility), Desembrulhar, Duplicar, Copiar/Recortar/Colar, Mover pra cima/baixo, Remover, Ver código.
- `helperCall` expansível mostrando a árvore do método (se estiver na mesma classe). `conditional` e `loop` como grupos rotulados ("Se …" / "Para cada …").

### 5.5 Paleta de widgets
Clique insere no selecionado (como filho; se o slot estiver cheio, como irmão logo abaixo). Arrastar insere onde soltar. Busca na paleta e **Ctrl+K** para inserção rápida por nome.
- **Layout:** Container, Row, Column, Stack, Positioned, Padding, Center, Align, SizedBox, Expanded, Flexible, Spacer, Wrap, Card, Divider, AspectRatio
- **Básico:** Text, RichText (básico), Icon, Image (asset/network), CircleAvatar, Placeholder
- **Botões e entrada:** ElevatedButton, FilledButton, OutlinedButton, TextButton, IconButton, FloatingActionButton, TextField, Checkbox, Switch, Slider, DropdownButton (básico)
- **Scroll e listas:** SingleChildScrollView, ListView (children), ListView.builder (itemCount fixo + item editável como modelo), GridView.count, PageView, ListTile
- **Estrutura:** Scaffold, AppBar, BottomNavigationBar, Drawer, SafeArea
- **Interação:** GestureDetector, InkWell

### 5.6 Propriedades
Gerado a partir do registro em `core/schema` (um único lugar define widget → props editáveis + tipo + como ler/escrever em Dart).
- **Tipos de campo:** texto, número, inteiro, bool, enum (dropdown), cor (picker + hex + `Colors.*` + cores do tema), `EdgeInsets` (todos / simétrico / individual), `BorderRadius`, `Alignment`, ícone (busca em `Icons.*` com prévia — embarque ~300 ícones Material comuns), imagem (assets do pubspec ou URL), `TextStyle` (tamanho, peso, cor, itálico, altura de linha, espaçamento, alinhamento), `BoxDecoration` (cor, raio, borda, sombra simples, gradiente linear simples).
- **Mínimo por widget:** Text (texto, estilo, alinhamento, maxLines, overflow) · Container (largura, altura, cor, padding, margin, raio, borda, sombra, alinhamento) · Row/Column (main/cross alignment, mainAxisSize, `spacing` se a versão do Flutter do projeto suportar) · Padding · SizedBox · Expanded/Flexible (flex) · Icon (ícone, tamanho, cor) · Image (fonte, largura, altura, fit) · botões (texto, estilo básico, ação) · AppBar (título, cor, centerTitle) · Scaffold (cor de fundo) · ListView/GridView (direção, padding, crossAxisCount, espaçamentos) · TextField (hint, label, obscureText, keyboardType).
- **Edição inline:** duplo clique (ou F2) num Text do canvas edita o texto no lugar.
- Cada alteração reflete na hora no canvas e marca o arquivo como modificado.

### 5.7 Ações (funções no-code)
Painel "Ações" no widget selecionado. Uma ação = **gatilho** + **lista de passos** executados em ordem.
- **Gatilhos:** Ao clicar (`onTap`/`onPressed`), Duplo clique, Clique longo, **Atalho de teclado**.
  - Widget sem callback (Container, Text, Image, Card…) é envolvido automaticamente com `GestureDetector` (ou `InkWell` se houver Material acima) — isso cobre "clicar em tal container".
  - **Atalho de teclado:** gravador de teclas (o usuário aperta a combinação: Ctrl+S, Enter, Esc, F1…). Gera `CallbackShortcuts` + `Focus(autofocus: true)` envolvendo a página (ou o widget) com `SingleActivator(LogicalKeyboardKey.x, control: true)`. Vários atalhos da mesma página no mesmo `CallbackShortcuts`.
- **Passos:**
  - Navegar para página (lista das páginas detectadas; empilhar ou substituir) → `Navigator.push(context, MaterialPageRoute(builder: (_) => const XPage()))` + import
  - Voltar → `Navigator.pop(context)`
  - Mostrar SnackBar (texto)
  - Mostrar diálogo (título, mensagem, botão OK)
  - Abrir URL (adiciona `url_launcher` via `flutter pub add` se faltar e avisa no console)
  - Imprimir no console (`debugPrint`)
  - Código personalizado (campo Dart livre com validação de sintaxe)
- Callbacks já existentes que o editor não reconhece aparecem como passo "Código personalizado" com o conteúdo original, editável.
- Ícone ⚡ na árvore e no canvas para widgets que têm ação.

### 5.8 Atalhos do editor
Ctrl+S salvar · Ctrl+Z desfazer · Ctrl+Y / Ctrl+Shift+Z refazer · Delete remover · Ctrl+D duplicar · Ctrl+C / X / V · Ctrl+↑/↓ mover entre irmãos · Esc seleciona o pai (de novo: limpa seleção) · F2 editar texto · Ctrl+Shift+W envolver com… · Ctrl+K inserir widget · Ctrl+P buscar página/widget · F5 rodar · Shift+F5 parar · Ctrl+R hot reload · Ctrl+Shift+R hot restart · Ctrl+0 ajustar zoom · Ctrl+/ lista de atalhos. Mostre o atalho nos tooltips.

### 5.9 Salvar, desfazer, backup
- Edições ficam em memória até salvar (Ctrl+S). Opção "Salvar automaticamente" (desligada por padrão; ligada = debounce de 1 s).
- Desfazer/refazer por snapshots do texto dos arquivos afetados (simples e confiável), sem limite fixo na sessão, com teto de memória razoável.
- Antes da **primeira gravação de cada arquivo na sessão**, copie o original para `%APPDATA%\FlutterLoom\backups\<projeto>-<hash>\<data-hora>\<caminho relativo>`. Não crie nenhum arquivo extra dentro do projeto do usuário. Mantenha os últimos 20 backups por projeto.
- Arquivo alterado por fora (VS Code, git): detectar com watcher e recarregar; se houver edição não salva, aviso com opções.
- Arquivo com erro de sintaxe: banner "Este arquivo tem erros", abre a visão de código e bloqueia edição visual até corrigir.

### 5.10 Compilar
Menu **Build**: APK (release), App Bundle, Windows (release), Web (release); também `pub get`, `clean`, `analyze`. Progresso no console; ao terminar, botão "Abrir pasta do build". Erros comuns com mensagem clara (ex.: Android SDK ausente).

### 5.11 Visão de código
- Painel "</>" com o arquivo atual, realce de sintaxe, rolando e destacando o trecho do widget selecionado.
- "Editar código deste widget": editor só daquele trecho; ao confirmar, valida e reaplica.

### 5.12 Configurações
Caminho do Flutter SDK (com "Detectar"), pasta padrão de projetos, salvar automaticamente, formatar ao salvar, dispositivo padrão do canvas, tema claro/escuro.

---

## 6. Fora do escopo agora
Não implemente — só deixe a arquitetura pronta pra crescer: backend (Firebase/Supabase), chamadas de API, variáveis de página/app e estado complexo, editor visual de tema, biblioteca de componentes, animações, multisseleção, IA, colaboração. Ideias vão para `REPORT.md > Próximos passos`.

---

## 7. Desempenho (requisitos, meça e registre)
- Build release com startup frio < 1,5 s até a tela inicial.
- Scanner e parser em isolates; nada pesado na thread de UI.
- Parse sob demanda por arquivo, com cache invalidado por hash/data de modificação.
- Edição de propriedade → canvas atualizado em < 50 ms; arquivo de 2.000 linhas sem travar.
- Rebuild só do que mudou (`select` do Riverpod, `const`, `RepaintBoundary` no canvas).
- Sem processos órfãos nem vazamento de memória ao abrir/fechar projetos várias vezes.

---

## 8. Fases de execução
Nesta ordem. Em cada fase: implementar → `flutter analyze` → testes → commit.

0. **Ambiente:** `flutter --version`, `flutter doctor -v`, `flutter config --enable-windows-desktop`. Registre no `REPORT.md`. Sem toolchain Windows (Visual Studio C++)? Continue desenvolvendo e validando com `flutter analyze` e `flutter test`, e anote.
1. **Esqueleto:** `flutter create --platforms=windows --org dev.antonyluiz flutterloom`; tema, ícone, janela, layout dos painéis vazio, configurações.
2. **Fixtures** em `test/fixtures/`, no mínimo 3 projetos: (a) contador padrão do `flutter create`; (b) app de 3 páginas com navegação; (c) página "bagunçada" de mundo real — métodos `_buildX()`, `if`/`for` em listas, ternários, widgets customizados com parâmetros, `Theme.of(context)`, comentários, código **não formatado**, `const` aninhado. Use `flutter pub get --offline` nelas.
3. **Parser + modelo + codecs**, com testes unitários sobre as fixtures.
4. **Operações de edição** (setProp, insert, remove, move, wrap, unwrap, duplicate) com testes de ida e volta: parse → editar → reparse sem erro, resto do arquivo idêntico. Para cada operação, um teste que copia a fixture para pasta temporária, aplica e roda `flutter analyze` nela (marque esses testes com `@Tags(['slow'])`).
5. **Tela inicial e scanner de projetos.**
6. **Árvore + canvas (interpretador) + seleção sincronizada.**
7. **Painel de propriedades + edição inline de texto.**
8. **Paleta + arrastar e soltar + menu de contexto.**
9. **Ações** (gatilhos, passos, atalhos de teclado).
10. **Salvar / desfazer / backup / watcher.**
11. **Integração com o flutter:** rodar, hot reload, builds, console.
12. **Atalhos do editor, visão de código, polimento visual, medições de desempenho.**
13. **Empacotamento:** `flutter build windows --release` + `installer/flutterloom.iss` (Inno Setup, com o ícone; não precisa compilar o instalador).
14. **Ciclo de polimento** enquanto houver tempo: zerar avisos, mais testes, casos-limite das fixtures, refinamento visual.

---

## 9. Definição de Pronto (verifique cada item e marque no relatório)
- [ ] `flutter analyze` sem erros nem avisos.
- [ ] `flutter test` passando; parser e todas as operações de edição testados nas 3 fixtures.
- [ ] `flutter build windows --release` gera o `.exe` (ou está documentado por que o ambiente não permitiu).
- [ ] Teste de widget/integração do fluxo completo: abrir fixture → selecionar um Text → trocar o texto → inserir Container numa Column → remover um widget → dar a um Container uma ação de clique que navega para outra página → adicionar atalho Ctrl+S que mostra SnackBar → salvar → a cópia da fixture passa no `flutter analyze`.
- [ ] Teste provando que nenhuma edição altera bytes fora do trecho editado (em arquivo não formatado).
- [ ] Ícone aplicado no executável e na interface.
- [ ] `README.md` (como rodar, como compilar, atalhos), `DECISIONS.md` e `REPORT.md` escritos.

---

## 10. Relatório final — `REPORT.md` (português)
1. Resumo do que funciona + roteiro pra testar em 2 minutos.
2. Como rodar e compilar.
3. Checklist da Definição de Pronto com status de cada item.
4. Medições de desempenho.
5. Pendências e bugs conhecidos.
6. Perguntas para o Antony (cada dúvida + a decisão provisória que você tomou).
7. Próximos passos sugeridos.

---

## Lembrete final
Não pergunte nada durante a execução. Decida, registre em `DECISIONS.md` e continue. Só pare quando a Definição de Pronto estiver cumprida ou não houver mais nada viável — e então entregue o `REPORT.md`.

---

## Apêndice A — SVG do ícone (fallback se `branding/` não existir)

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#0B1222"/>
      <stop offset="1" stop-color="#1B1548"/>
    </linearGradient>
    <radialGradient id="glow" cx="0.3" cy="0.25" r="0.6">
      <stop offset="0" stop-color="#3B82F6" stop-opacity="0.28"/>
      <stop offset="1" stop-color="#3B82F6" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="warp" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#67E8F9"/>
      <stop offset="1" stop-color="#2563EB"/>
    </linearGradient>
    <linearGradient id="weftTop" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#818CF8"/>
      <stop offset="1" stop-color="#D946EF"/>
    </linearGradient>
    <linearGradient id="weftMid" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#F472B6"/>
      <stop offset="1" stop-color="#FB923C"/>
    </linearGradient>
    <linearGradient id="thread" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#F8FAFC"/>
      <stop offset="1" stop-color="#CBD5E1"/>
    </linearGradient>
    <linearGradient id="shadeDown" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#000" stop-opacity="0.5"/>
      <stop offset="1" stop-color="#000" stop-opacity="0"/>
    </linearGradient>
    <linearGradient id="shadeRight" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#000" stop-opacity="0.5"/>
      <stop offset="1" stop-color="#000" stop-opacity="0"/>
    </linearGradient>
    <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#FFF" stop-opacity="0.22"/>
      <stop offset="0.5" stop-color="#FFF" stop-opacity="0"/>
    </linearGradient>
    <clipPath id="clipThread"><rect x="560" y="150" width="56" height="520" rx="28"/></clipPath>
    <clipPath id="clipTop"><rect x="280" y="200" width="500" height="150" rx="75"/></clipPath>
    <clipPath id="clipWarp"><rect x="280" y="200" width="150" height="640" rx="75"/></clipPath>
    <clipPath id="clipMid"><rect x="280" y="470" width="440" height="140" rx="70"/></clipPath>
    <clipPath id="clipThreadOverMid"><rect x="540" y="440" width="100" height="240"/></clipPath>
  </defs>
  <rect width="1024" height="1024" rx="224" fill="url(#bg)"/>
  <rect width="1024" height="1024" rx="224" fill="url(#glow)"/>
  <g transform="translate(-18 17)">
    <rect x="560" y="150" width="56" height="520" rx="28" fill="url(#thread)"/>
    <rect x="280" y="200" width="500" height="150" rx="75" fill="url(#weftTop)"/>
    <rect x="280" y="200" width="500" height="150" rx="75" fill="url(#sheen)"/>
    <rect x="560" y="350" width="56" height="42" fill="url(#shadeDown)" clip-path="url(#clipThread)"/>
    <rect x="430" y="200" width="48" height="150" fill="url(#shadeRight)" clip-path="url(#clipTop)"/>
    <rect x="280" y="200" width="150" height="640" rx="75" fill="url(#warp)"/>
    <rect x="280" y="200" width="150" height="640" rx="75" fill="url(#sheen)" opacity="0.6"/>
    <rect x="280" y="610" width="150" height="48" fill="url(#shadeDown)" clip-path="url(#clipWarp)"/>
    <rect x="280" y="470" width="440" height="140" rx="70" fill="url(#weftMid)"/>
    <rect x="280" y="470" width="440" height="140" rx="70" fill="url(#sheen)"/>
    <rect x="616" y="470" width="40" height="140" fill="url(#shadeRight)" clip-path="url(#clipMid)"/>
    <g clip-path="url(#clipThreadOverMid)">
      <rect x="560" y="150" width="56" height="520" rx="28" fill="url(#thread)"/>
    </g>
  </g>
</svg>
```
