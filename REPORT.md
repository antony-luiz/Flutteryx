# Flutteryx — Relatório

Sessão autônoma de 24 → 25/10/2026. Máquina: Windows 11, Intel Core i3-1005G1 (1,2 GHz), Intel UHD Graphics, Flutter 3.47.1 / Dart 3.13.1, Visual Studio 2022 (toolchain Windows OK). Histórico em git (`git log --oneline`, 14 commits).

## 1. Resumo do que funciona

- **Tela inicial:** escolhe a pasta raiz (escaneada em isolate até 3 níveis, ignorando `build/`, `.dart_tool/`, plataformas etc.), cards com nome, caminho, data e plataformas, busca, recentes no topo, **Abrir pasta…** e **Novo projeto** (`flutter create`).
- **Editor estilo FlutterFlow:** barra própria (logo, projeto, seletor de página, dispositivo, zoom, indicador de não salvo, Salvar, Rodar/Hot reload/Restart/Parar, Build), painéis redimensionáveis e lembrados, console recolhível.
- **Leitura do código real:** páginas (`Scaffold` no build, inclusive `State.build`) e componentes; árvore com widgets, widgets do projeto, métodos `_buildX()` expandidos, `if`/ternário ("Se …"), `for`/`.map` ("Para cada …") e blocos de código não interpretados (`</>`), que nunca são reescritos.
- **Canvas instantâneo:** interpretador que gera widgets reais (≈90 tipos) numa moldura de celular/tablet/desktop/personalizado, com tema do `MaterialApp`, argumentos da página (`widget.title`), widgets customizados expandidos, seleção (contorno ciano + etiqueta), hover (violeta tracejado), zoom (Ctrl+scroll), rolagem da página com a roda do mouse, pan (Espaço+arrastar / botão do meio), duplo clique ou F2 para editar texto, arrastar da paleta/árvore com indicador de onde vai cair, menu de contexto.
- **Propriedades** geradas do schema: texto, número, bool, enum, cor (picker HSV + hex + `Colors.*` + cores do tema), EdgeInsets (todos/simétrico/individual), raio, alinhamento (grade 3×3), ícone (busca em 426 ícones), imagem (assets do pubspec ou URL), TextStyle (tamanho, peso, cor, itálico, altura, espaçamento), decoração (cor, raio, borda, sombra, gradiente — movendo `color` para o `BoxDecoration`), cores de botão (`styleFrom`), valores não literais como "expressão" editável.
- **Árvore:** sincronizada com o canvas, arrastar para reordenar/mover respeitando slots, menu com Envolver com… (15 wrappers), Desembrulhar, Duplicar, Copiar/Recortar/Colar, Mover, Remover, Ver/editar código.
- **Paleta** com os 47 widgets pedidos, busca e Ctrl+K; clique insere como filho ou irmão.
- **Ações no-code:** ao clicar / duplo clique / clique longo (envolve em `InkWell`/`GestureDetector` quando preciso) e **atalhos de teclado da página** com gravador de teclas (`CallbackShortcuts` + `Focus`); passos: navegar (push/replace, com import), voltar, SnackBar, diálogo, abrir URL (`flutter pub add url_launcher`), console, código personalizado (validado). Callbacks existentes viram passos reconhecidos ou "código personalizado". ⚡ na árvore e no canvas.
- **Código sempre válido:** edições cirúrgicas (fora do trecho, byte a byte igual), vírgulas/indentação/CRLF preservados, `const` corrigido (remove onde ficou inválido, empurra para irmãos, adiciona em código novo), imports adicionados sem duplicar, formatação mantida em arquivos já formatados (síncrona até ~16 mil caracteres, em isolate acima disso).
- **Páginas:** criar (`lib/pages/<nome>_page.dart`), renomear (classe, `_XState`, arquivo, imports e referências), excluir (com confirmação), definir página inicial (`home:` do MaterialApp).
- **Salvar/desfazer/backup:** Ctrl+S, salvamento automático opcional, desfazer/refazer por snapshots (edições seguidas na mesma propriedade viram um passo), backup antes da 1ª gravação de cada arquivo em `%APPDATA%\Flutteryx\backups\…` (20 sessões), watcher que recarrega alterações externas ou mostra conflito, arquivo com erro de sintaxe bloqueia a edição visual com aviso; após salvar roda `dart analyze` e mostra erros em Problemas com **Desfazer**.
- **Integração com o Flutter:** localiza o SDK (configuração → `FLUTTER_ROOT` → `where flutter`), lista dispositivos (`flutter devices --machine` + web-server), `flutter run` com hot reload/restart pelo stdin, hot reload automático ao salvar, parar com `q` + `taskkill /T /F` em 3 s, todos os processos filhos encerrados ao fechar; builds APK/AppBundle/Windows/Web, pub get, clean, analyze, "Abrir pasta do build" e mensagens claras para erros comuns; logs coloridos com `arquivo.dart:linha` clicável (seleciona o widget e abre o código).
- **Visão de código** com realce (re_highlight), rolando e destacando o widget selecionado; "Editar código deste widget".
- **Configurações:** SDK (com Detectar), pasta padrão, salvar automático, formatar ao salvar, dispositivo padrão, tema claro/escuro.

### Roteiro para testar em 2 minutos

1. `flutter build windows --release` (ou use o build já gerado) e rode `build\windows\x64\runner\Release\flutteryx.exe`.
2. Copie uma fixture para uma pasta sua (para não alterar as fixtures dos testes): `xcopy /E /I test\fixtures\nav_app %TEMP%\loom_demo\nav_app`.
3. Na tela inicial, **Escolher pasta…** → `%TEMP%\loom_demo` → abra **nav_app** (abre na `HomePage`).
4. Clique no texto "Bem-vindo ao Nav App" no canvas e mude o texto no painel da direita (ou dê duplo clique nele).
5. Aba **Adicionar** → arraste **Container** para dentro da coluna (a linha ciano mostra onde cai).
6. Com o Container selecionado: **Ações → Adicionar ação → Ao clicar → Adicionar passo → Navegar para página → SettingsPage → Aplicar**.
7. `Esc` até selecionar a raiz da página → seção **Atalhos de teclado da página** → clique no gravador, aperte `Ctrl+S` → passo **Mostrar SnackBar** → Aplicar.
8. `Ctrl+S` (o console mostra "Salvo"). Abra `lib/pages/home_page.dart` no VS Code: o código está lá, formatado.
9. Para rodar de verdade: escolha **Chrome** ou rode `flutter create --platforms=windows .` na cópia e escolha **Windows** → ▶ (`F5`).

## 2. Como rodar e compilar

Ver [README.md](README.md). Resumo: `flutter pub get`, `flutter run -d windows`, `flutter build windows --release` (executável em `build\windows\x64\runner\Release\`), instalador com `iscc installer\flutterloom.iss` (Inno Setup; não compilado nesta sessão).

## 3. Definição de Pronto

| Item | Status |
|---|---|
| `flutter analyze` sem erros nem avisos | ✅ "No issues found!" (nem infos) |
| `flutter test` passando; parser e todas as operações testados nas 3 fixtures | ✅ **90 testes passando** em `flutter test` (todas as tags, ~6 min): 60 de núcleo (parser, codecs, operações, ações), 8 de `flutter analyze` em cópias das 3 fixtures, controller, fluxo completo, arrastar/rolar, `flutter run` real, telas e medições |
| `flutter build windows --release` gera o `.exe` | ✅ `build\windows\x64\runner\Release\flutteryx.exe` (pasta com ~33 MB) |
| Teste do fluxo completo (abrir fixture → trocar texto → inserir Container → remover → ação de navegação → atalho Ctrl+S com SnackBar → salvar → `flutter analyze` na cópia) | ✅ `test/flow_test.dart` (dirigido pela UI onde viável: árvore, painel de propriedades, paleta, tecla Delete; ação e atalho pelo controller) |
| Teste provando que nenhuma edição altera bytes fora do trecho editado (arquivo não formatado) | ✅ grupo "byte identity on unformatted code" em `test/core/edit_ops_test.dart` (setProp, texto, insert, remove, duplicate, move, wrap, remoção de const, CRLF) |
| Ícone no executável e na interface | ✅ `windows/runner/resources/app_icon.ico` + logo na barra de título e na tela inicial |
| README, DECISIONS e REPORT | ✅ |

Testes extras além do pedido: `flutter run -d windows` real (iniciar → hot reload → hot restart → parar, sem processos órfãos), arrastar-e-soltar na árvore e da paleta para o canvas, controller (páginas, watcher, conflito, desfazer agrupado, erro de sintaxe), testes de tela (PNG em `docs/screenshots/`) e robustez em projetos reais (abaixo).

## 4. Medições de desempenho

Build **release** nesta máquina (i3-1005G1), página gerada com **2.118 linhas** (`tool/bench_main.dart`):

| Medição | Resultado | Meta |
|---|---|---|
| Parse do arquivo (analyzer → árvore LoomNode) | 4–6 ms | — |
| **Edição de propriedade → canvas atualizado** (operação + reparse + interpretar + quadro) | **mediana 44 ms**, pior 76 ms | < 50 ms ✅ (mediana) |
| ↳ detalhamento (medianas) | operação 6 ms · reparse 8 ms · interpretar ~6 ms · quadro 15 ms | |
| Checagem "arquivo formatado?" (1× no carregamento, em isolate) | 118–169 ms | fora do caminho crítico |
| Formatar o arquivo inteiro (em isolate, 400 ms após editar arquivos grandes) | 117–160 ms | fora do caminho crítico |
| Cache de subárvores no canvas (mesmo arquivo, modo debug) | 328 → 190 ms por edição (−42%) | |

Inicialização a frio (`tool/measure_startup.ps1`, processo → primeiro quadro):

| App | Tempo |
|---|---|
| Flutteryx release | 1,86–2,6 s (mediana ≈ 1,9 s) |
| ↳ só o código do Flutteryx (`main()` → primeiro quadro) | 123–188 ms |
| App vazio do `flutter create` (mesma máquina, release) | 1,7–3,1 s (mediana ≈ 1,8 s) |

➡️ A meta de **< 1,5 s não foi atingida nesta máquina**, mas o gargalo é o engine do Flutter (Impeller/OpenGL ES via ANGLE na GPU integrada): um app vazio leva o mesmo tempo. O Flutteryx adiciona ~0,1–0,2 s. Vale medir numa máquina mais forte.

Outros números:
- Abrir projeto (parse de todos os arquivos + checagem de formatação, em isolate): nav_app (4 arquivos) ~0,4–0,55 s em modo debug.
- Robustez em código real (cópias temporárias, somente leitura — `tool/robustness.dart`): **c_o_n_tconfig** (117 arquivos), **device_doc_order** (128), **devicedoc**, **active_flow** (88) — ≈ 11.700 operações (envolver, remover, duplicar, desembrulhar, setar propriedade, inserir, mover) em nós amostrados: **0 resultados com erro de sintaxe e 0 exceções** (as operações que não se aplicam são recusadas com mensagem). Parse de 117–128 arquivos em ~260 ms (JIT).
- Canvas em código real (`test/canvas_robustness_test.dart`): c_o_n_tconfig 40/40 classes renderizadas (só avisos de overflow na largura de celular); device_doc_order 45/46 (2 erros de layout sem limite contidos nos próprios nós).
- Processos: o teste `cli` confirma que, após Parar, não sobra nenhum processo do app nem do `flutter`. Uma execução sob carga pesada mostrou o app ainda vivo 2 s depois do `q`; agora o Parar captura os processos descendentes antes e mata os que sobreviverem (teste repetido: OK).

## 5. Pendências e bugs conhecidos

- **Inicialização < 1,5 s** não atingida nesta máquina (ver acima). Tentei desligar o Impeller por variável de ambiente; o engine release ignora a chave.
- **Não testei clicando no executável real** (a sessão foi sem supervisão e sem acesso à tela): a interface foi validada por testes de widget, testes de fluxo e capturas renderizadas (`docs/screenshots/`). Itens que só a janela real exercita — arrastar a janela pela barra própria, diálogos nativos de pasta (`file_picker`), aviso de alterações não salvas ao fechar — precisam de uma conferência manual rápida.
- O canvas mostra a página na altura do dispositivo; páginas longas **rolam com a roda do mouse** sobre o dispositivo (a rolagem vai para o `SingleChildScrollView`/`ListView`/`GridView` sob o cursor). Não há modo "página inteira" (altura livre); dá para simular com o dispositivo **Personalizado** (ex.: `390x2400`).
- `Drawer`/`endDrawer` não aparecem no canvas (só na árvore). `DropdownButton` e `PageView` têm prévia simplificada; `RichText` mostra só spans literais.
- `build()` com vários `return`: o editor usa o último `return` de nível superior.
- Widgets customizados só são expandidos com argumentos literais; dentro deles o clique seleciona a instância. Widgets com estado mostram o build com valores desconhecidos como texto do código.
- Edição inline (duplo clique/F2) só para textos literais; textos com interpolação editam-se como expressão.
- Renomear página troca identificadores por token (não usa o analyzer resolvido): um identificador homônimo da classe em outro contexto também seria trocado (improvável com nomes `XxxPage`).
- Excluir página remove o arquivo e seus imports; navegações para ela ficam quebradas e aparecem em Problemas após salvar.
- Atalhos de teclado só no nível da página (não por widget).
- Em arquivos grandes (> 16 mil caracteres) a formatação acontece ~0,4 s depois da edição (o código mostra a versão não formatada por um instante).
- A checagem de compilação pós-salvar depende do SDK; sem SDK não há aba Problemas do analyzer (só erros de sintaxe).
- O histórico de desfazer é da sessão (não persiste ao fechar).

## 6. Perguntas para o Antony

1. **Meta de inicialização:** nesta máquina nenhum app Flutter abre em < 1,5 s. Você mede no seu PC principal? *Provisório:* mantive o engine padrão (Impeller) e documentei os números.
2. **Rolagem do canvas:** quer que a prévia mostre a página inteira (altura livre, como o FlutterFlow) em vez da moldura do dispositivo? *Provisório:* moldura fixa + árvore para o que está abaixo da dobra.
3. **Renomear com o analyzer resolvido** (mais preciso, porém mais pesado) ou o rename por tokens atual é suficiente? *Provisório:* por tokens.
4. **Atalhos por widget** (além da página) são necessários? *Provisório:* só página.
5. **Projetos do FlutterFlow:** o Flutteryx edita bem o código gerado pelo FlutterFlow (testado nos seus projetos, em cópias), mas editar localmente diverge da versão na nuvem. Quer um aviso ao abrir projetos com `flutter_flow/` ou isso é o uso esperado? *Provisório:* nenhum aviso.
6. **Onde criar páginas novas:** `lib/pages/<nome>_page.dart` com `StatelessWidget`. Prefere outra convenção (ex.: `lib/screens/`, Stateful por padrão)? *Provisório:* `lib/pages/`, Stateless.
7. **Formatação:** arquivos que não estavam formatados nunca são reformatados (só o trecho editado). Quer uma opção "formatar sempre"? *Provisório:* respeitar o estilo existente.

## 6.1 Ajustes após o primeiro uso (25/10)

- A janela **abre e fica sempre maximizada** (sem botão de restaurar; arrastar/duplo clique na barra não restaura; Win+↓ volta a maximizar). Componentes sem `Scaffold` aparecem no fundo escuro do editor em vez de branco.
- **Projetos do FlutterFlow:** a prévia passou a entender os padrões gerados pelo FlutterFlow: `children: [...].divide(...)` / `.addToStart/.addToEnd/.around` (eram 150 ocorrências só no devicedoc, que deixavam colunas vazias), `Widget(...).animateOnPageLoad(...)`, `wrapWithModel(child:)`, `PopScope` e outros wrappers transparentes (que antes alteravam o tamanho da página), cores e estilos de `FlutterFlowTheme.of(context)` (lidos de `lib/flutter_flow/flutter_flow_theme.dart`) com `.override(...)`, `valueOrDefault(...)`, `FFButtonWidget` + `FFButtonOptions`, `MediaQuery.sizeOf(context)` com o tamanho do dispositivo escolhido, `EdgeInsetsDirectional.fromSTEB`, `AlignmentDirectional`, `BackdropFilter`/`ImageFilter.blur` e `Material` com elevação e forma.
- Prévia mais fiel a projetos FlutterFlow (2ª rodada): `cond ? destaque : normal` com condição desconhecida mostra o estado normal (as abas e filtros apareciam todos "selecionados" em azul claro); `if`s alternativos numa lista (`x == 1`/`x == 2`… e pares `sel`/`!sel`) mostram só um; Row/Column com `Expanded` em espaço infinito não derrubam mais a página inteira; todos os 8.825 ícones Material; `TextFormField` + `InputDecoration` completos; `FlutterFlowIconButton`, `FlutterFlowDropDown`, `FaIcon`, `Switch.adaptive` e marcadores para tabela/calendário; textos dinâmicos aparecem como dica curta em vez do código inteiro.
- Teste de estresse refeito nos projetos reais (cópias): ~15.200 operações, 0 quebras de sintaxe; devicedoc renderiza 58 de 60 classes.

## 6.2 Novos espaços de trabalho (25/10)

- **Trilho à esquerda** com três modos: **Construir** (editor visual), **App State** e **Código**.
- **App State** (`lib/app_state.dart` do FlutterFlow): tabela com nome, tipo, persistida e valor padrão editável (texto, checkbox, número ou código Dart para listas/cores); **adicionar** variável (com opção de persistir via `secureStorage`/`prefs`) e **remover** (avisa quantos usos `FFAppState().x` existem e onde). Edições cirúrgicas: o valor de reset em `deleteX` acompanha o padrão; remover apaga campo, getter/setter, auxiliares (`addTo…`, `removeFrom…`) e o bloco em `initializePersistedState`. Testado no app_state.dart real do devicedoc (54 variáveis, em memória): nenhuma edição quebra a sintaxe.
- **Código**: `main.dart`, `app_state.dart`, custom functions, custom actions e custom widgets com realce de sintaxe, desfazer e Ctrl+S; botões para criar **custom action** (arquivo no padrão FlutterFlow + export no `index.dart`) e **custom function**.
- Esses arquivos (e `lib/flutter_flow/`, `lib/backend/`, `lib/auth/`) **não aparecem mais** em Páginas/Componentes.
- **Olho na árvore** para `if`, ternários e `Visibility`: mostra/esconde no canvas (ou alterna então/senão) sem mudar o código, como o "Show in UI Builder".

## 6.3 Flutteryx (25/10)

- **Novo nome e logo:** o app passa a se chamar **Flutteryx** (`flutteryx.exe`, título, ícone do executável e logo nova do kit em `branding/`). Configurações e backups mudam para `%APPDATA%\Flutteryx` (a pasta antiga `FlutterLoom` é movida automaticamente). O nome interno do pacote Dart continua `flutterloom` (só aparece nos imports).
- **Problemas como no FlutterFlow:** a barra Saída/Problemas de baixo saiu. No topo há um indicador (✓ verde, ou contador laranja/vermelho) que abre o painel **Problemas** com as abas Erros · Avisos · Saída (logs de execução e build). O projeto inteiro é analisado ao abrir e após cada salvamento.
- **Tema:** cores do FlutterFlow (`flutter_flow_theme.dart`, tema claro e escuro) agrupadas como no FlutterFlow, com edição, adição e remoção de cores personalizadas; em projetos Flutter puros, cor-semente do `MaterialApp` + cores próprias em `lib/theme/app_colors.dart`. As cores do projeto aparecem no seletor de cores.
- **Assets:** grade com miniaturas das imagens, fontes, animações e outros arquivos de `assets/`; adicionar arquivos (copiados para `assets/images`, `assets/fonts`… e declarados no `pubspec.yaml`), copiar caminho, usar a imagem no canvas e remover (com cópia guardada nos backups).

## 6.4 Editor de fluxo de ações e ícones (25/10)

- **Contagem de avisos:** os ~3300 "avisos" ao abrir projetos FlutterFlow eram dicas de estilo (lints `info` do `dart analyze`), não erros. Agora a aba Avisos só conta avisos reais; as dicas ficam fora.
- **Editor de fluxo (como o Action Flow Editor do FlutterFlow):** clicar numa ação (Ao clicar, duplo clique, pressionar e segurar, atalhos de teclado) abre uma janela com gatilhos à esquerda, blocos no centro e propriedades à direita. Botões **+** entre os blocos inserem ações, **Condição (se/senão)** com ramos VERDADEIRO/FALSO e **Parar fluxo**. Condições aceitam qualquer expressão Dart, com atalhos para variáveis do App State. O código existente (`if/else`, `return;`, ações reconhecidas) é lido como blocos; trechos desconhecidos viram blocos de código. **Salvar** só aparece quando há mudanças.
- **Ligações dos blocos:** condições se dividem em VERDADEIRO/FALSO e os ramos se juntam abaixo; canvas com arrastar, rolagem e zoom (Ctrl + roda).
- **Ações no-code (como no FlutterFlow):** blocos numerados ("Ação 3", "Ação condicional 2") com o nome legível (`statosCONEXAO == 3`, sem `FFAppState().`). Novos blocos reconhecidos e editáveis por formulário: Atualizar App State, Atualizar estado da página (definir / incrementar / decrementar / alternar + "atualizar a tela"), Abrir Bottom Sheet (componente, parâmetros, cor, arrastar), Navegar com GoRouter (`context.pushNamed/goNamed`, "Permitir voltar"), `context.safePop()`, Fechar teclado, Atualizar tela e Ações personalizadas (`actions.x()` com resultado opcional). Condições têm editor visual: primeiro valor → comparação → segundo valor, "Aplicar condição oposta" e várias condições com E/OU; valores escolhidos numa lista (App State, estado da página, parâmetros, funções personalizadas ou valor fixo). Medido num projeto FlutterFlow real (cópia só leitura): 234 callbacks, 600 blocos, 89% viram blocos no-code e 100% voltam a gerar código válido.
- **Pacotes:** nova aba lateral para as dependências do `pubspec.yaml` (editar versão, adicionar via `flutter pub add` ou versão fixa, remover, `flutter pub get`), editando o arquivo sem perder comentários e com backup.
- **Busca e nomes:** campo de busca nas Páginas e na Árvore; páginas e componentes aparecem com o nome do FlutterFlow (`homev2` em vez de `Homev2Widget`).
- **Ícones:** `FaIcon`/`FontAwesomeIcons.*` (font_awesome_flutter) e `IconData(0x…, fontFamily: …)` agora aparecem no canvas. A propriedade ícone abre uma lista pesquisável com abas Material e Font Awesome; trocar entre elas converte `Icon` ↔ `FaIcon` e adiciona o import.

## 6.5 App State próprio e licenças (25/10)

- **App State fora do FlutterFlow:** projetos do FlutterFlow continuam com `FFAppState` (sem conversão). Os demais podem ativar o `AppState` do Flutteryx (aba App State › "Ativar App State", ou marcado por padrão no "Novo projeto"): `lib/app_state.dart` sem pacotes extras + `AppStateScope` no `main.dart`; páginas que o usam ganham `AppState.watch(context)` sozinhas. As ações e condições geram `AppState()` ou `FFAppState()` conforme o projeto, e `setState` em vez de `safeSetState` fora do FlutterFlow. Testado com `flutter analyze` numa cópia do projeto de exemplo.
- **Sobre e licenças:** Configurações › "Sobre e licenças" mostra a versão, o aviso de produto independente (sem afiliação com FlutterFlow/Google) e a lista completa de licenças dos pacotes. Textos padrão do Flutter (menus, diálogos) agora em português.

## 6.6 Supabase, "Ao carregar a página" e correção do uart_logger (25/10)

- **uart_logger não abria:** a prévia quebrava porque o painel lateral usa `static const width = 330.0` da própria classe, que o interpretador não lia (largura infinita → erro de layout). Constantes estáticas de widgets e States agora são avaliadas, e `CrossAxisAlignment.stretch` num eixo sem limite deixa de forçar tamanho infinito.
- **Aba Supabase:** mostra a conexão (URL e anon key mascarada) e as tabelas/colunas como no FlutterFlow. Em projetos do FlutterFlow o esquema vem das classes geradas em `lib/backend/supabase` (offline). Online, o esquema é lido pela Management API com um **token de acesso pessoal** (o Supabase não libera mais o esquema só com a anon key); o token fica só em `%APPDATA%\Flutteryx\supabase`, nunca no projeto. Em projetos que não são do FlutterFlow, "Conectar" cria `lib/supabase_config.dart`, chama `Supabase.initialize` no `main.dart` e adiciona `supabase_flutter`.
- **Ao carregar a página:** seção nas propriedades da página (raiz selecionada). Lê/grava o `SchedulerBinding.instance.addPostFrameCallback` do `initState`, como o FlutterFlow (cria o `initState` e o import quando faltam).
- **Ação "Consulta Supabase":** consultar, inserir, atualizar e excluir linhas, com filtros (igual, diferente, maior, menor, contém), campos, ordenação e onde guardar o resultado. Gera `XTable().queryRows/insert/update/delete` em projetos do FlutterFlow e `Supabase.instance.client.from(...)` nos demais. No devicedoc (cópia só leitura): 27 consultas e 14 ações de carregamento viram blocos; 100% do código volta válido.

## 6.7 Blocos do FlutterFlow: App State, ação periódica, carregamento e animações (26/10)

- **Atualizar App State / estado da página:** um bloco define vários campos (como o "Set Fields" do FlutterFlow) e escolhe a atualização da tela: reconstruir todas as páginas (`FFAppState().update`), só a atual (`safeSetState`), a página pai (`_model.updatePage`) ou nenhuma.
- **Ação periódica:** bloco com ações dentro, gravado como `_model.instantTimer = InstantTimer.periodic(...)` (ou `Timer.periodic` fora do FlutterFlow); intervalo, "executar já" e nome do timer editáveis. O campo `InstantTimer?` é criado no `*_model.dart` e cancelado no `dispose()`. Bloco "Parar ação periódica" (`?.cancel()`).
- **Ao carregar a página/componente:** a seção usa o nome certo para componentes e a raiz da árvore ganha um ícone quando há ações ao carregar.
- **Animações:** itens da árvore com `.animateOnPageLoad/animateOnActionTrigger` ganham ▶; a seção "Animações" mostra os efeitos do `animationsMap` (Fade, Mover, Escala…) com curva, duração, atraso e valores inicial/final editáveis.
- Medido no devicedoc (cópia só leitura): 187 callbacks + 14 ações de carregamento, 851 blocos, 3 ações periódicas; todo o código volta válido e igual ao original (fora chaves `{}` acrescentadas em `if`).

## 6.8 _shouldSetState, condições na árvore, splash e instância única (26/10)

- **`_shouldSetState` automático:** as linhas de controle que o FlutterFlow gera (`var _shouldSetState = false;`, `= true` após ações com resultado, `if (_shouldSetState) safeSetState(...)` antes de "Parar" e no fim) não aparecem mais como blocos; o Flutteryx lembra onde estavam e as reescreve iguais. Em fluxos novos com resultado em `_model` elas são geradas pela mesma regra. No devicedoc, 13 de 14 fluxos voltam idênticos (o outro só ganha um `const` num SnackBar).
- **Condições na árvore:** "Se …" (`if` em listas e `?:`) usam o mesmo editor visual dos blocos de ação (valor, comparação, valor, oposta, várias condições); o código fica na seção "Código".
- **Splash nativa:** janela com a logo assim que o programa abre (antes do Flutter carregar), fechada no primeiro quadro; imagem gerada por `tool/make_icon.py`.
- **Instância única:** abrir de novo traz a janela existente para a frente (mutex `Local\Flutteryx.SingleInstance`). Testado no executável: 1 processo após a segunda abertura.

## 6.9 Listas no App State, zoom, bloco Esperar, versões e GitHub (26/10)

- **Listas do App State** (`List<String|int|double|bool>` com valores simples) aparecem como no FlutterFlow: "List<String> · N itens", abre e mostra um campo por item (sem `[ ]` nem aspas), remover e "Adicionar item"; grava uma linha por item. Listas calculadas continuam como código.
- **Editor de ações:** a roda do mouse dá zoom no ponto do cursor (arrastar move; Shift/Ctrl + roda rolam).
- **Bloco "Esperar (delay)"** (grupo TEMPO): `await Future.delayed(Duration(milliseconds: …))` em ms, segundos ou minutos; reconhece o código do FlutterFlow e o reescreve no mesmo formato.
- **Versões** (nova aba na barra lateral): "Salvar versão" com descrição, uma versão automática por dia (configurável), lista com arquivos alterados e "Voltar para esta" (o estado atual é salvo antes, então dá para desfazer). O histórico é um repositório Git privado em `%APPDATA%\Flutteryx\history`, fora da pasta do projeto (o `.git` do projeto não é tocado); `build/`, `.dart_tool/` etc. ficam de fora.
- **GitHub:** liga o projeto a um repositório (cria o `.git` se precisar), "Commit e enviar" (commit de tudo + `push -u origin <branch>`) e "Receber (pull --ff-only)". O login é o do Gerenciador de Credenciais do Git.

## 7. Próximos passos sugeridos

- Modo "página inteira" no canvas com rolagem, prévia de Drawer/BottomSheet e estados (`if` então/senão alternáveis).
- Variáveis de página/app e estado (setState / Riverpod) como passos de ação; chamadas de API; Firebase/Supabase.
- Editor visual de tema (ColorScheme, TextTheme) gravando no `ThemeData` do `MaterialApp`.
- Biblioteca de componentes do próprio projeto na paleta (arrastar `StatCard` etc. com parâmetros).
- Multisseleção, alinhamento/distribuição, animações implícitas.
- Rename/referências com `AnalysisContextCollection` em isolate; "localizar usos".
- Persistir histórico de desfazer por projeto; instalador compilado + atualização automática.
- IA (Claude) para "descreva a tela" → árvore de widgets, sempre como edição revisável do código.
