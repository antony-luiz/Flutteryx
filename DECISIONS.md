# Decisões de projeto

Cada item: **decisão** — motivo — *alternativa descartada*.

## Estrutura e ambiente

1. **O projeto Flutter foi criado na própria pasta `C:\FF_Projetos\flutterloom`** (com `flutter create --project-name flutterloom .`), não numa subpasta `flutterloom/flutterloom`. — A pasta já tinha o nome do app e o `PROMPT.md`; aninhar só criaria confusão de caminhos. — *Subpasta `flutterloom/`.*
2. **Versões resolvidas pelo `pub get`:** analyzer 14.6.0, dart_style 3.1.14, flutter_riverpod 3.4.3, window_manager 0.5.2, file_picker 13.2.0, re_highlight 0.0.3, path/path_provider/collection/yaml/pub_semver. `cupertino_icons` foi removido (não usado). — Pedido do prompt: versões estáveis mais recentes que resolvem juntas e o mínimo de dependências. — *flutter_highlight (sem manutenção, mais pesado).*
3. **Color picker próprio** (HSV + hue + alfa + hex + `Colors.*` + cores do tema). — Evita uma dependência e permite o atalho "cores do tema" (`Theme.of(context).colorScheme.x`). — *flex_color_picker.*
4. **`path_provider` ficou nas dependências, mas as configurações usam `%APPDATA%` diretamente** (como pede o prompt: `%APPDATA%\Flutteryx\settings.json`). — O caminho exigido não é o `getApplicationSupportDirectory()`. — *Usar path_provider para tudo.*
5. **Fixtures com `flutter create` real** (contador com o template atual, que usa *dot shorthands* `.center` e fim de linha CRLF no Windows) e duas escritas à mão. As pastas de plataforma das fixtures foram removidas (não são necessárias para `analyze`). A pasta `test/` do contador foi removida para o `flutter test` da raiz não tentar rodá-la. — Mantém as fixtures pequenas e realistas.

## Modelo e parser

6. **IDs estáveis = caminho estrutural** (`HomePage/body/child/children.2`). Sobrevivem a edições de propriedade e reparse; operações estruturais devolvem o id novo do nó criado/movido. Se o id some, a seleção sobe para o ancestral mais próximo que existe. — Simples, determinístico e sem estado extra no arquivo. — *IDs por hash de conteúdo (mudam a cada edição) ou comentários marcadores no código (violaria "código é a fonte da verdade").*
7. **Parse com `parseString` (sem resolução de tipos).** Widget × valor é decidido por nome: chamada com nome Maiúsculo = construtor; slots conhecidos (`child`, `children`, `body`…) por schema + lista genérica; classes do projeto que estendem `StatelessWidget/StatefulWidget` viram `customWidget`. — Rápido (4–6 ms para 2.000 linhas em release) e funciona com arquivo incompleto. — *AnalysisContextCollection a cada edição (lento, precisa do SDK resolvido).*
8. **Renomear página = renomear tokens identificadores** (via scanner do analyzer, ignora strings e comentários) em todos os arquivos de `lib/` + `_XState`, e reescrever imports para o arquivo renomeado. — Nomes de classe de página são únicos na prática; não depende de resolução completa. — *AnalysisContextCollection + SearchEngine (mais preciso, porém muito mais pesado e frágil de configurar com o SDK do usuário).* Registrado em Perguntas.
9. **Checagem de compilação após salvar via `dart analyze --format=machine`** do SDK do usuário, em segundo plano. Erros vão para "Problemas" com botão "Desfazer". — Usa exatamente o analisador do projeto do usuário. — *Rodar o analyzer resolvido dentro do app.*
10. **Expressões viram uma IR pequena (`LoomExpr`)** enviável entre isolates: literais, refs (`Colors.red`), chamadas, propriedades, índice, aritmética, ternário, closures, desconhecido. O canvas e o painel avaliam essa IR; o que não é entendido aparece como "expressão" com o código original.
11. **Dot shorthands do Dart 3.10 (`.center`, `.all(8)`)** são representados com tipo `.` e resolvidos pelo tipo esperado do argumento (tabela `expectedTypeFor`). — O template atual do `flutter create` já usa isso. O editor sempre **escreve** a forma completa (`MainAxisAlignment.center`), válida em qualquer versão.
12. **`if`/ternário mostram o ramo "então" na prévia; `for`/`.map` renderizam 3 itens de exemplo** (ou os valores reais quando a lista é literal). — Prévia previsível; a árvore mostra os dois ramos.
13. **Build com vários `return`:** usa-se o último `return` de nível superior do `build`. — Cobre o padrão "early return de loading". Registrado nas pendências.

## Edição de código

14. **Toda operação = lista de `SourceEdit` sobre o texto original**, aplicada de uma vez; listas (argumentos e `children`) usam um `SeparatedList` que cuida de vírgulas, quebras de linha, indentação e CRLF. — Garante que fora do trecho editado o arquivo fica byte a byte igual (há teste para isso em arquivo não formatado).
15. **Formatação:** arquivo que já estava formatado (`format(src) == src`, checado no carregamento, em isolate) é reformatado após cada edição. Para arquivos grandes (> 16.000 caracteres) a formatação roda **em isolate, 400 ms depois**, e substitui o buffer só se nada mudou nesse meio tempo (sem criar passo extra de desfazer). — Formatar 2.000 linhas custa ~120–160 ms em release; fazer isso de forma síncrona estouraria os 50 ms. — *Formatar só ao salvar (o código visto no painel `</>` ficaria "torto" por um tempo).*
16. **Regras de `const`:** quando um valor que certamente não é constante entra numa expressão `const`, removem-se os `const` dos ancestros explícitos (e `const x =` vira `final`) e o `const` é **empurrado para os irmãos** que continuam constantes (`const SizedBox(...)`). Código novo ganha `const` nas partes que **certamente** são constantes (lista branca de construtores conferida com o analyzer no Flutter 3.47 — ex.: `Container`, `AppBar`, `ListView`, `GestureDetector`, `BorderRadius.circular`, `Border.all` **não** são const). Dentro de contexto const, `const` redundantes do trecho novo são removidos. — Mantém o código compilando e sem avisos de lint na maioria dos casos. — *Rodar o analyzer resolvido para decidir const (lento).*
17. **Container:** ao setar raio/borda/sombra/gradiente num `Container` com `color:`, o argumento `color` é substituído por `decoration: BoxDecoration(color: ..., ...)` (uma única edição). Bordas são escritas como `BorderRadius.all(Radius.circular(n))` (forma const). — Regra 7 do prompt.
18. **Edição aninhada cirúrgica:** `style.fontSize`, `decoration.labelText`, `style.backgroundColor` (botões) editam apenas o argumento dentro do `TextStyle`/`InputDecoration`/`styleFrom` existente; se o estilo é do tema (`Theme.of(context).textTheme.x`), vira `...?.copyWith(fontSize: 18)`. — Não destrói o código do usuário.
19. **Remover um widget de slot obrigatório** (ex.: `child` de `Expanded`, `onPressed` de botão) troca por `const SizedBox()` / `() {}` em vez de apagar o argumento. — Mantém o código compilando.
20. **Duplicar só dentro de listas**; em slot único o editor avisa. — Evita gerar código inválido.

## Ações

21. **Gatilho em widget sem callback** (Container, Text…) envolve com `InkWell` se houver `Scaffold/Material/Card/Drawer/Dialog` acima, senão `GestureDetector` — numa única edição com o callback já preenchido. Remover a última ação desembrulha. A seleção passa para o widget (agora filho do wrapper).
22. **Ações aplicadas com botão "Aplicar"** (rascunho local por card). — Evita dezenas de reescritas do callback enquanto o usuário monta os passos. — *Aplicar a cada tecla.*
23. **Atalhos de teclado ficam no nível da página** (`CallbackShortcuts` + `Focus(autofocus: true)` em volta da raiz do `build`), todos no mesmo mapa; o import de `services.dart` é adicionado. — O prompt permite "a página (ou o widget)"; o nível da página cobre o caso de uso (Ctrl+S, Esc, F1…). *Atalho por widget* ficou para depois.
24. **Navegação gera `const XPage()`** (todas as páginas criadas têm construtor const sem parâmetros) e adiciona o import relativo quando a página está em outro arquivo.
25. **"Abrir URL"** adiciona `url_launcher` com `flutter pub add` se faltar e avisa no console.

## Salvar, histórico, arquivos

26. **Desfazer por snapshots de texto** dos arquivos afetados, sem limite de passos e com teto de ~64 milhões de caracteres; edições seguidas na mesma propriedade (até 1,5 s entre elas) viram um passo só.
27. **Criar/renomear/excluir página ficam em memória até salvar** (arquivo novo = buffer; excluído = marcador). Desfazer funciona normalmente; ao salvar, arquivos são criados/apagados.
28. **Backups:** uma pasta por sessão (`<data-hora>`) com os originais antes da primeira gravação de cada arquivo; mantêm-se as 20 sessões mais recentes por projeto. Nada é escrito dentro do projeto do usuário.
29. **Watcher com `Directory.watch` em `lib/`** com debounce de 250 ms; nossas próprias gravações são ignoradas comparando com o texto em disco conhecido.
30. **Reparse do arquivo editado é síncrono na thread de UI** (4–8 ms para 2.000 linhas em release); o carregamento do projeto inteiro (parse + checagem de formatação) e o scanner de pastas rodam em `Isolate.run`. — Mandar a árvore de volta de um isolate custaria mais que o próprio parse. — *Isolate por edição.*

## Canvas e desempenho

31. **Canvas = interpretador LoomNode → widgets reais**, dentro de `IgnorePointer`; seleção/hover por hit-test manual em marcadores (`RenderNodeMarker`) que registram suas caixas. Para `Expanded/Flexible/Positioned/Spacer` o marcador vai **dentro** do widget de ParentData; para `AppBar` usa-se um marcador que implementa `PreferredSizeWidget`.
32. **Cache de subárvores entre quadros** (chave = id + tamanho + hash do trecho fonte): partes não alteradas da página reaproveitam a mesma instância de widget e o Flutter pula o rebuild. Reduziu ~40% o tempo edição→canvas numa página de 2.000 linhas.
33. **Tema da prévia:** lido de `MaterialApp(theme: ...)` (`colorSchemeSeed`, `ColorScheme.fromSeed`, `ThemeData.dark/light`, `brightness`...). `Theme.of(context)` na prévia é "localizado" como no app real (tamanhos de fonte da tipografia).
34. **Argumentos da página na prévia:** se a página é criada em algum lugar com argumentos literais (ex.: `home: MyHomePage(title: 'Demo')`), eles alimentam `widget.title` no canvas.
35. **Widgets customizados simples são expandidos** com os argumentos literais da chamada (e valores padrão); clicar dentro deles seleciona a instância.
36. **`spacing` em Row/Column só aparece no painel se o SDK for ≥ 3.27.**
37. **Fonte da interface: Segoe UI** (nativa do Windows; nenhuma fonte embarcada → executável menor).

## Processos

38. **`flutter` é chamado pelo caminho absoluto do `flutter.bat` com `runInShell: true`**, sempre com `workingDirectory` = pasta do projeto (caminhos com espaço/acento não passam por argumentos). Parar = `q` no stdin e, após 3 s, `taskkill /PID <pid> /T /F`. Todos os PIDs filhos ficam num registro e são encerrados ao fechar o app.
39. **Inicialização:** não foi possível atingir < 1,5 s **nesta máquina** (i3-1005G1 + Intel UHD): um app vazio do `flutter create` em release leva ~1,7–3,1 s até o primeiro quadro; o Flutteryx leva ~1,9–2,3 s, dos quais só ~140 ms são código do Flutteryx (`main()` → primeiro quadro). Tentei desativar o Impeller por variável de ambiente; o engine release ignora a chave. Ver REPORT.md.

## App State

40. **`FFAppState` não é convertido.** Projetos do FlutterFlow mantêm o formato deles: converter para outro formato quebraria o vai-e-volta com o FlutterFlow (o próximo export sobrescreveria tudo). O Flutteryx lê e edita o `FFAppState` no lugar.
41. **`AppState` próprio para os demais projetos:** mesma forma do `FFAppState` (singleton, campo `_x` + getter/setter, `update()`), para que o mesmo codec, o editor de ações e as condições funcionem nos dois. Sem dependências: `ChangeNotifier` + `InheritedNotifier` (`AppStateScope` em volta do `runApp`); páginas que leem `AppState()` recebem `AppState.watch(context);` automaticamente. Não há persistência nesta versão (os campos "persistida" só existem no formato do FlutterFlow).

## IA

42. **Aba IA com três motores:** OpenRouter (agente próprio, portado do Eterna Code), Claude Code (`claude -p --output-format stream-json`) e Codex (`codex exec --json`). O prompt vai pelo stdin, nunca como argumento, para não passar pelas aspas do `cmd`; um `claude.exe` real (também o que vem com o app Claude, em `%LOCALAPPDATA%\Claude-Data\…\claude-code`) tem preferência sobre o atalho `.cmd`.
43. **Escolha automática do OpenRouter:** um modelo barato faz a triagem (simples/médio/complexo), o que escolhe o modelo e o `reasoning.effort` (baixo/médio/alto). Três passos seguidos com todas as ferramentas falhando sobem um nível; erro 402 ou saldo zero passa para os modelos `:free`. Os IDs ficam em `ModelConfig` (sem opção na interface: é sempre automático). — O Eterna Code não tinha esforço separado: o esforço segue o nível.
44. **Menos tokens:** saídas de ferramentas cortadas (primeiro erro + últimas linhas, ~2.000 tokens), saídas de pedidos antigos encurtadas para 300 caracteres, `read_file` por trecho, prompt de sistema e ferramentas fixos no começo (cache; `cache_control` para modelos Anthropic). O guia `.flutteryx/GUIDE.md` não vai no prompt: a IA lê só o trecho de que precisa.
45. **Só a pasta do projeto:** o agente do OpenRouter passa todo caminho pelo `Sandbox` (inclusive links/junções) e não tem terminal livre: só `flutter analyze`, `dart format` e `flutter pub get`, mais o `flutteryx-check` em processo. O Claude Code roda com `--permission-mode acceptEdits` e uma lista fechada de ferramentas; o Codex com `--sandbox workspace-write`.
46. **Perguntar antes de editar:** no OpenRouter, cada edição é um cartão com o diff (Aplicar/Recusar). Claude Code e Codex não conseguem parar para perguntar pelo Flutteryx: antes da tarefa o Flutteryx tira uma cópia dos arquivos (em memória, sem `build/`, `.dart_tool/`, `.git/`) e no fim mostra os arquivos mudados com Manter/Desfazer. Toda tarefa pode ser desfeita enquanto o app estiver aberto.
47. **Chave do OpenRouter:** login pelo navegador com PKCE (servidor em `127.0.0.1:<porta livre>`, como no Eterna Code) e a chave gravada em `%APPDATA%\Flutteryx\ai\openrouter.key` cifrada com DPAPI (chamada direto por `dart:ffi`; só o usuário do Windows lê). Sem pacote HTTP novo: `HttpClient` do `dart:io`.
48. **Conversa por projeto** em `.flutteryx/ai/chat.json`, com um `.gitignore` (`*`) na pasta; a pasta é invisível para a própria IA. Edições não salvas do editor são salvas antes de a IA começar, para não virarem conflito.
49. **Motores automáticos:** por padrão responde a primeira IA de código instalada (Claude Code, Codex, Gemini CLI) e, sem nenhuma, o OpenRouter. O seletor da aba mostra só ícones (o nome aparece no selecionado) do OpenRouter e dos CLIs instalados; escolher um à mão fica salvo (`aiEngineChoice`, vazio = automático), e se ele for desinstalado volta ao automático. O login de cada CLI é conferido (`claude auth status --json`, `codex login status`, arquivos do `~/.gemini`) e, se faltar, o cartão "Entrar" abre a janela de login do próprio CLI (`claude auth login`, `codex login`, `gemini`) e confere a cada 3 s até terminar.
50. **Modelo e esforço dos CLIs embaixo da caixa de mensagem** (como no Claude Code), guardados por IA (`aiCliModels`, `aiCliEfforts`; vazio = padrão da conta): Claude Code com `--model fable|opus|sonnet|haiku` e `--effort low…max`; Codex com `-m` e `-c model_reasoning_effort=…`; Gemini CLI só com `-m auto|pro|flash|flash-lite` (não tem esforço). "Outro…" aceita qualquer nome de modelo. No OpenRouter aparece só "Modelo e esforço automáticos".
