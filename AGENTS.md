# Regras obrigatórias para qualquer IA que edite o Flutteryx

Valem para Claude Code, Codex, Gemini, Cursor, Copilot ou qualquer outro
assistente que altere este repositório. Siga todas, em toda tarefa, sem
precisar que o usuário peça de novo. As regras do `CLAUDE.md` (design,
i18n, formatação, verificação) continuam valendo junto com estas.

1. **Widget criado ou editado = testar a exclusão.** Ao criar ou alterar um
   widget (aba "Adicionar", `lib/core/schema/widget_schema.dart`, codecs em
   `lib/core/edits/`), teste também excluí-lo: o código dele e tudo o que foi
   gerado junto (estado do widget, campos do model/State, helpers em
   `lib/widgets/`, imports, `FutureBuilder`/wrappers ocultos) tem de sair
   junto, e o projeto tem de continuar sem erros de `flutter analyze`.
   Cubra isso com um teste em `test/`.

2. **Sempre atualizar o "assistente de IA" no final.** Toda correção ou
   mudança no que o editor entende, gera ou oferece vai para o guia da IA
   (`lib/core/project/ai_guide.dart`) e, quando couber, para o verificador
   (`lib/core/check/project_check.dart`, `bin/flutteryx_check.dart`), na mesma
   tarefa.

3. **Projetos originais do FlutterFlow, sem edição:**
   `C:\PROJETOS\projetos do flutterflow`. São a base de como o FlutterFlow
   escreve o código. Só leitura: nunca altere nada nessa pasta.

4. **Olhe esses projetos antes de gerar código.** Pegue deles a base do código
   (nomes, estrutura, model, estado, temas, ações). O que existe só no
   FlutterFlow (`FlutterFlowTheme`, `FFAppState`, `flutter_flow_util`,
   `safeSetState`, `FFLocalizations`…) só entra quando o projeto aberto vier
   do FlutterFlow (`isFlutterFlowProject`); em projeto Flutteryx/Flutter puro
   use o equivalente nativo do Flutter.

5. **Widgets novos (aba "Adicionar") sem dependências novas.** Use Flutter
   nativo sempre que possível. Crie o widget completo: todas as propriedades
   editáveis no painel, eventos/ações, estado do widget quando ele produz um
   valor (texto digitado, data escolhida, item selecionado), pré-visualização
   no canvas e exclusão limpa (regra 1).

6. **Tradução em português e inglês.** Todo texto da interface vai em
   `tr('…')`/`trf('… {0}', [x])` com o português como chave e a tradução em
   `lib/app/i18n_en.dart`. `test/i18n_test.dart` não pode falhar.

7. **Widgets acompanham o idioma do app.** Quando o app tem idiomas, todo
   widget com texto segue o idioma escolhido, no canvas (botão de idioma da
   pré-visualização) e no app gerado. Calendário, seletores de data/hora e
   botões padrão usam `MaterialLocalizations.of(context)` — nunca nomes de
   mês, dia ou botão fixos em português ou inglês. Todo widget novo com texto
   próprio expõe esse texto como propriedade editável que aceita texto
   traduzido (`getText`). Teste com o idioma trocado.

8. **Sempre gerar o instalador no final.** Feche o app
   (`taskkill //IM flutteryx.exe //F`), depois rode
   `powershell -File tool/build_installer.ps1` (gera o .exe). Não publique o
   instalador em lugar nenhum (regra 10).

9. **Mudou algo que afeta os templates? Corrija os templates na mesma tarefa.**
   Criar um projeto por template, ou uma página ou componente por modelo, nunca
   pode dar erro. Isso vale para `assets/templates/` e
   `lib/core/project/project_templates.dart` (projetos prontos),
   `lib/core/project/page_models.dart` e `lib/core/project/model_import.dart`
   (páginas e componentes), e para o que eles usam: widgets, codecs, código
   gerado, ações, tema e dependências. Depois de uma mudança assim, rode:
   `flutter test test/core/template_analyze_test.dart --tags cli` (fora da suíte
   normal) e `flutter test test/model_import_test.dart`.

   **Ao atualizar o Flutter base** (`recommendedFlutterVersion` em
   `lib/core/flutter_cli/flutter_versions.dart`, que também é o Flutter que
   compila o Flutteryx): rode os dois testes e a suíte completa **com essa
   versão**, corrija templates, modelos e dependências que quebrarem, e só então
   suba a constante. Reveja também `minimumFlutterVersion` se o código gerado
   passar a exigir uma versão mais nova. Quem tiver um Flutter mais antigo recebe
   um balão ao abrir o app, mesmo que tenha escolhido "Não mostrar novamente" na
   base anterior; a aba Flutter só oferece "Atualizar" para a recomendada.

10. **Quem publica uma versão é o dono do projeto.** Nunca publique nada por
    conta própria (GitHub Releases, sites, lojas). O Flutteryx não tem servidor
    próprio: nada de licença, teste grátis, verificação de atualizações,
    contagem de usuários ou envio de relatos para um servidor. Não volte a
    colocar nenhum bloqueio nem chamada a um servidor do Flutteryx sem o dono
    pedir.

    Quando o usuário pedir para **preparar uma versão**:
    0. Rode a suíte completa `flutter test --exclude-tags "cli,perf,screenshot"` (em
       lotes de até 10 min) e corrija o que falhar. Só aqui ela é obrigatória: nas
       outras tarefas rode apenas os testes ligados ao que mudou.
    1. Suba `version:` no `pubspec.yaml` (versão e build, ex. `0.1.49+50`).
    2. Feche o app e rode `powershell -File tool/build_installer.ps1`.
    3. Mostre ao usuário:
       - **a versão exata com o build** (ex. `0.1.49+50`);
       - **o caminho** do .exe;
       - **todas as alterações** desde a versão anterior;
       - **o que não foi testado** (no app aberto, em outra versão do Flutter etc.);
       - **um rascunho da nota** em português e em inglês, em tópicos com `• `,
         para ele copiar ou mudar.

11. **Lembrete do Flutter base a cada 3 meses.** A próxima revisão é
    `flutterBaseNextReview` em `lib/core/flutter_cli/flutter_versions.dart`. Se a
    data chegou, avise o usuário ao terminar a tarefa, dizendo a versão base, a
    estável mais recente e há quantos dias foi lançada. Há sempre **uma única**
    versão recomendada: a **última correção da versão grande anterior** (com a
    3.50 lançada, a base é a última 3.47.x), nunca a versão grande mais nova.
    Correção de segurança ou de bug grave não espera os 3 meses. Não mude a base
    sem ele pedir (siga a regra 9 quando mudar). Depois que ele decidir, mudando
    ou não, ponha a data 3 meses à frente. Confira também ao preparar uma
    versão (regra 10).

    O Flutteryx é compilado com a base: `tool/build_installer.ps1` usa
    `C:\src\flutter-versions\<versão>\flutter` quando existe e para com erro se o
    Flutter em uso for outro. Rode os testes com essa mesma versão.

12. **Certificados raiz do app a cada 3 meses.** O Flutteryx leva sua própria lista
    (a da Mozilla) em `lib/core/net/ca_bundle.dart`, porque um Windows recém-instalado
    tem poucos certificados e as conexões do app (IA, Supabase dos projetos, publicação,
    downloads) seriam recusadas. A próxima revisão é `caBundleNextReview` nesse arquivo.
    Se a data chegou, avise o usuário ao terminar a tarefa e, com o ok dele, rode
    `powershell -File tool/update_ca_bundle.ps1` (nunca edite o arquivo à mão), depois
    `flutter test test/core/bundled_certificates_test.dart --tags cli` e leve a lista
    nova na próxima versão. Não espere a data se a Mozilla remover uma autoridade por problema
    de segurança, ou se um serviço do app trocar para um certificado fora da lista.
    Nunca desligue a verificação de certificados (`badCertificateCallback`).
    Se o app passar a usar um site novo (download, API, serviço), inclua-o em
    `certificateHosts` (`lib/core/toolchain/toolchain.dart`), para o Windows já
    buscar o certificado dele antes das instalações.
    Confira também ao preparar uma versão (regra 10).

13. **Só o instalador (.exe).** O Flutteryx sai apenas como instalador do
    Windows (Inno Setup, `installer/flutteryx.iss`). Não há versão na Microsoft
    Store nem pacote .msix; não crie um sem o dono pedir.

14. **Sempre commit no final.** Ao terminar cada tarefa, com os testes passando,
    faça o commit no branch em uso. Só faça `git push` para o repositório que o
    dono escolheu, e nunca faça push forçado. Antes do commit, confira que nenhuma
    chave real entrou: chaves e tokens ficam só na máquina de quem usa
    (`%APPDATA%\Flutteryx`, `%USERPROFILE%\.flutteryx`), nunca no repositório.

15. **Mude só o necessário para a tarefa.** Não reescreva, renomeie, reformate nem
    "melhore" código, testes, textos ou arquivos que a tarefa não pede. Nada de
    refatoração, limpeza ou mudança de comportamento por conta própria. Se notar
    algo fora da tarefa que vale corrigir, avise o usuário em vez de mudar. O
    `dart format` vale só para os arquivos que a tarefa alterou.

16. **Siga as pastas, os nomes e as bibliotecas que o projeto já usa.** Antes de
    criar um arquivo, veja onde ficam os parecidos (`lib/core/…`, `lib/features/…`,
    `lib/app/…`, `test/…`, `tool/…`) e coloque-o no mesmo lugar. Use o mesmo padrão
    de nomes de arquivos, classes, providers e funções. Use as bibliotecas que já
    estão no `pubspec.yaml` (Riverpod para estado, os componentes de
    `lib/app/ui_kit.dart` etc.). Só adicione uma dependência nova se o usuário
    pedir ou concordar.

17. **Na dúvida, pergunte antes.** Se durante a tarefa surgir qualquer dúvida
    (o que o usuário quis dizer, qual de dois caminhos seguir, se algo fora do
    pedido deve mudar, um arquivo ou visual que dá para ler de mais de um
    jeito), pare e pergunte ao usuário antes de fazer. Não escolha por conta
    própria nem "resolva depois". Junte as dúvidas numa pergunta só quando
    der.

18. **Mudou algo na tela? Faça o teste visual antes de entregar.** Toda mudança
    visível (tela, balão, diálogo, botão, painel, espaçamento) é conferida numa
    captura real, não só pelos testes: rode
    `flutter test test/screenshot_test.dart --tags screenshot` (para o editor
    com um projeto, `LOOM_SHOT_PROJECT` com uma **cópia** de uma fixture,
    `LOOM_SHOT_CLASS` e `LOOM_SHOT_VIEWS=1`; capturas em `LOOM_SHOTS`), abra a
    imagem e confira posição, alinhamento, tamanho e cores no tema escuro (e no
    claro com `LOOM_SHOT_LIGHT=1` quando a cor mudar). Se a tela mudada ainda
    não tem captura, acrescente uma em `test/screenshot_test.dart`. Só diga que
    está pronto depois de ver que ficou certo, e conte ao usuário o que foi
    conferido.

19. **Coisa nova na tela = coisa nova na pesquisa.** Toda aba, seção, painel, tela,
    comando ou configuração nova que o usuário possa querer abrir entra na pesquisa
    da barra de cima (paleta de comandos, `buildPaletteCommands` em
    `lib/features/editor/command_palette.dart`), na mesma tarefa, com palavras-chave
    em português e inglês e abrindo direto no lugar certo (veja
    `appSettingsSectionRequest` e `settingsTabRequest`). Ao renomear ou remover,
    atualize a entrada também.

20. **Sempre simples para o usuário ver e saber o que fazer.** Toda tela, aba,
    painel ou lista vazia diz em uma frase curta o que fazer e traz um botão que
    leva direto até lá (ex.: aba Pontos vazia → "Adicionar ponto de parada").
    Textos curtos e diretos, sem termo técnico sem explicação; todo ícone sem texto
    tem dica (tooltip). Recurso novo que hoje só funciona pelo código ganha também
    um caminho visual quando couber (como os pontos de parada nas ações).

21. **Tela nova com a cara das que já existem.** Antes de desenhar uma tela, diálogo,
    aba ou painel novo, ache o mais parecido que o programa já tem e copie a estrutura
    dele: mesmo tamanho, margens, título, abas, busca, linhas da lista e botões. Diálogo
    de escolher itens segue o "Importar de outro projeto"
    (`lib/features/editor/import_project_dialog.dart`): `Dialog` com largura máxima
    640, margem 22/20/22/16, título 16 negrito, frase de ajuda 12 apagada, abas
    `Segmented` com a contagem no nome, busca `TextField` com lupa, lista de
    `ListTile` densos (sem cartões com borda) e botões embaixo à direita (texto para
    cancelar, `FilledButton` para o principal). **Página com seções** (Configurações,
    Configurações do app, Dados, Versões e qualquer nova) usa sempre `SideNavLayout`
    (menu de 230 à esquerda com `SideNavSection`, `SideNavItem` e `SideNavAdd`) e
    cada seção começa com `SectionPageHeader` (ícone igual ao do menu, título, botões
    em `actions` e frase de ajuda); o que o usuário cria (variáveis, tipos, enums)
    fica listado no próprio menu. Áreas de trabalho (Construir, Código, Depurar, IA)
    seguem DESIGN.md › Workspaces. Nunca monte cabeçalho ou menu lateral à mão.
    Nada de layout, cores, cartões ou tamanhos
    de texto próprios quando já existe um jeito no programa; na dúvida, mostre uma
    captura ao usuário antes (regra 17).

22. **Ícones sempre no mesmo padrão (Tabler).** Todo ícone novo da interface do
    Flutteryx vem do conjunto Tabler outline (`flutter_tabler_icons`): use
    `LoomIcons` (`lib/app/icons.dart`) e, se o mesmo significado aparecer em mais
    de um lugar, acrescente-o lá. Não misture com `Icons.*` do Material nem com o
    Font Awesome (exceções: ícones dos widgets da aba "Adicionar" e
    do canvas, e logos de marcas). Mesmo significado = mesmo ícone em todo lugar
    (menu lateral, pesquisa, menus, diálogos); dois lugares diferentes nunca usam
    o mesmo ícone. Tamanhos e cores em DESIGN.md › Icons (cinza `textSecondary`,
    ciano só no item ativo). Desde 30/11/2026 todas as telas do editor
    (`lib/features`, `lib/app`) usam só Tabler; um `Icons.*` novo nelas é erro.

23. **Painel lateral no padrão compacto.** Todo painel estreito ao lado do canvas
    ou de uma área de trabalho (painel Construir, inspetor de propriedades e
    qualquer novo) segue DESIGN.md › Side panels: uma barra só, sem título, com
    `Segmented` de ícones (só a aba ativa mostra o nome, as outras têm dica),
    botões de ícone à direita e, quando o painel cria algo, um único `+`
    preenchido no lugar de uma aba "Adicionar"; logo abaixo, um divisor fino com
    o que está aberto (página, widget); grupos separados pelo mesmo divisor, não
    por títulos em MAIÚSCULAS nem cartões; propriedades divididas em categorias
    (Layout · Estilo · Dados · Ações · Avançado): toda `Section`
    nova do inspetor diz em qual `tab` fica. Use as peças `PanelToolbar`,
    `iconSegments`, `PanelIconButton` e `PanelDivider` do `ui_kit`. Não invente
    outro cabeçalho ou outro jeito de trocar de aba num painel lateral.

24. **Animações sempre do conjunto padrão.** Tudo o que anima na tela usa os
    tokens `LoomMotion` (`lib/app/theme.dart`) e segue DESIGN.md › Motion: só
    três tipos. **Estado** (hover, segmento ativo) em `LoomMotion.fast`;
    **troca de aba** (abas, `Segmented` que troca conteúdo, vistas do painel
    lateral, categorias do inspetor, seções de `SideNavLayout` via
    `sectionKey`, áreas de trabalho) com `TabFade(tabKey: …)` em volta do
    conteúdo; **balão** (menus, diálogos, paleta, popovers, dicas) com fade em
    `LoomMotion.popup`: todo `PopupMenuButton`/`showMenu` leva
    `popUpAnimationStyle: LoomMotion.popupStyle` e `showGeneralDialog` usa
    `LoomMotion.popup` + `loomPopupTransition`. Nada de `Duration`/`Curves`
    soltos para animação, nem `waitDuration` em `Tooltip`. Animações leves: só
    opacidade e deslocamento de 4px, sem blur, sombra animada ou repetição.
    Tipo novo de animação só com o ok do usuário, entrando antes em
    DESIGN.md › Motion.

25. **Todo clicável tem efeito ao passar o mouse.** Botão, link de ação, ícone
    clicável e linha de lista mostram o fundo `hover` arredondado (DESIGN.md ›
    Everything clickable shows a hover fill). Ação terciária "+ Adicionar …" usa
    sempre `AddLink` (ou `AddMenuLink` quando abre um menu) do `ui_kit`, nunca um
    `InkWell` solto em volta do texto; ícone ou texto pequeno clicável com `InkWell`
    leva `borderRadius` e um pouco de padding. Desativado fica escuro e sem efeito.

## Checklist de fim de tarefa

- [ ] `dart format` (largura 100) nos arquivos alterados (nunca em
      `test/fixtures`).
- [ ] `flutter analyze` limpo.
- [ ] Testes ligados ao que mudou passando (a suíte completa
      `flutter test --exclude-tags "cli,perf,screenshot"` só ao preparar a
      versão, regra 10).
- [ ] Exclusão do widget testada (regra 1).
- [ ] Guia da IA e verificador atualizados (regra 2).
- [ ] Traduções pt/en (regra 6).
- [ ] Widget com texto acompanha o idioma do app (regra 7).
- [ ] Instalador (.exe) gerado, sem publicar (regras 8 e 13).
- [ ] Templates, páginas e componentes prontos sem erro (regra 9).
- [ ] Nada publicado nem servidor do Flutteryx adicionado; ao preparar uma versão:
      versão exata, o .exe, alterações, pendências de teste e rascunho da nota
      pt/en mostrados (regra 10).
- [ ] Lembrete do Flutter base conferido (regra 11).
- [ ] Lembrete dos certificados raiz conferido (regra 12).
- [ ] Commit feito; push só para o repositório escolhido pelo dono (regra 14).
- [ ] Só o necessário para a tarefa foi alterado (regra 15).
- [ ] Pastas, nomes e bibliotecas seguem os que o projeto já usa (regra 16).
- [ ] Dúvidas da tarefa perguntadas ao usuário antes de fazer (regra 17).
- [ ] Mudança visível conferida numa captura de tela (regra 18).
- [ ] Aba, seção, tela ou comando novo adicionado à pesquisa (regra 19).
- [ ] Telas vazias com próximo passo e botão; textos curtos e diretos (regra 20).
- [ ] Tela nova segue a estrutura de uma parecida que já existe (regra 21).
- [ ] Página com seções usa `SideNavLayout` + `SectionPageHeader` (regra 21).
- [ ] Ícones novos em Tabler, pelo `LoomIcons` (regra 22).
- [ ] Painel lateral segue DESIGN.md › Side panels (regra 23).
- [ ] Animações só do conjunto `LoomMotion` / `TabFade` (regra 24).
- [ ] Todo clicável novo tem efeito ao passar o mouse (`AddLink` nos "+ …") (regra 25).
