import 'i18n.dart';

/// All user-facing strings (pt-BR), centralised for future translation.
abstract final class S {
  static String get appName => tr('Flutteryx');

  // Home
  static String get projects => tr('Projetos');
  static String get recent => tr('Recentes');
  static String get allProjects => tr('Todos os projetos');
  static String get searchProjects => tr('Buscar projetos…');
  static String get openFolder => tr('Abrir pasta…');
  static String get newProject => tr('Novo projeto');
  static String get rootFolder => tr('Pasta de projetos');
  static String get chooseRoot => tr('Escolher pasta…');
  static String get rescan => tr('Escanear de novo');
  static String get scanning => tr('Procurando projetos Flutter…');
  static String get noProjects => tr('Nenhum projeto Flutter encontrado nesta pasta.');
  static String get noRoot => tr('Escolha a pasta onde ficam seus projetos Flutter.');
  static String get notAFlutterProject =>
      tr('Esta pasta não contém um projeto Flutter (pubspec.yaml com flutter: sdk: flutter).');
  static String get projectName => tr('Nome do projeto');
  static String get projectNameHint => tr('meu_app (minúsculas e _)');
  static String get parentFolder => tr('Pasta onde criar');
  static String get create => tr('Criar');
  static String get cancel => tr('Cancelar');
  static String get creating => tr('Criando projeto…');
  static String get modified => tr('Modificado');
  static String get invalidProjectName =>
      tr('Use letras minúsculas, números e _ (começando por letra).');

  // Editor chrome
  static String get save => tr('Salvar');
  static String get saved => tr('Salvo');
  static String get unsaved => tr('Alterações não salvas');
  static String get run => tr('Rodar');
  static String get hotReload => tr('Hot reload');
  static String get hotRestart => tr('Hot restart');
  static String get stop => tr('Parar');
  static String get build => tr('Build');
  static String get device => tr('Dispositivo');
  static String get page => tr('Página');
  static String get zoom => tr('Zoom');
  static String get fitZoom => tr('Ajustar zoom');
  static String get backToProjects => tr('Voltar aos projetos');
  static String get settings => tr('Configurações');
  static String get shortcuts => tr('Atalhos');
  static String get undo => tr('Desfazer');
  static String get redo => tr('Refazer');

  // Left panel
  static String get pages => tr('Páginas');
  static String get tree => tr('Árvore');
  static String get addWidget => tr('Adicionar');
  static String get components => tr('Componentes');
  static String get newPage => tr('Nova página');
  static String get newComponent => tr('Novo componente');
  static String get importFromProject => tr('Importar de outro projeto');
  static String get componentNameHint => tr('Ex.: Card de produto');
  static String get pageName => tr('Nome da página');
  static String get pageNameHint => tr('Ex.: Perfil (gera ProfilePage)');
  static String get rename => tr('Renomear');
  static String get delete => tr('Excluir');
  static String get setAsHome => tr('Definir como página inicial');
  static String get homePage => tr('Página inicial');
  static String get confirmDeletePage => tr(
    'Excluir a página e o arquivo? Esta ação pode ser desfeita com Ctrl+Z enquanto o projeto estiver aberto.',
  );
  static String get searchWidgets => tr('Buscar widget…');
  static String get noPageSelected => tr('Selecione uma página para editar.');

  // Tree context menu
  static String get wrapWith => tr('Envolver com…');
  static String get unwrap => tr('Desembrulhar');
  static String get duplicate => tr('Duplicar');
  static String get copy => tr('Copiar');
  static String get cut => tr('Recortar');
  static String get paste => tr('Colar');
  static String get moveUp => tr('Mover para cima');
  static String get moveDown => tr('Mover para baixo');
  static String get remove => tr('Remover');
  static String get editCode => tr('Editar código');
  static String get selectParent => tr('Selecionar pai');

  // Properties
  static String get properties => tr('Propriedades');
  static String get layout => tr('Layout');
  static String get style => tr('Estilo');
  static String get text => tr('Texto');
  static String get actions => tr('Ações');
  static String get otherProps => tr('Outras propriedades');
  static String get noSelection => tr('Selecione um widget no canvas ou na árvore.');
  static String get reset => tr('Remover valor');
  static String get opaqueCode =>
      tr('Código que o Flutteryx não interpreta visualmente. Edite como texto.');
  static String get customWidgetParams => tr('Parâmetros do componente');
  static String get all => tr('Todos');
  static String get symmetric => tr('Simétrico');
  static String get individual => tr('Individual');
  static String get horizontal => tr('Horizontal');
  static String get vertical => tr('Vertical');
  static String get top => tr('Topo');
  static String get bottom => tr('Base');
  static String get left => tr('Esquerda');
  static String get right => tr('Direita');
  static String get themeColors => tr('Cores do tema');
  static String get materialColors => tr('Cores Material');
  static String get fontSize => tr('Tamanho');
  static String get fontWeight => tr('Peso');
  static String get italic => tr('Itálico');
  static String get lineHeight => tr('Altura da linha');
  static String get letterSpacing => tr('Espaçamento');
  static String get width => tr('Largura');
  static String get color => tr('Cor');
  static String get blur => tr('Desfoque');
  static String get offset => tr('Deslocamento');
  static String get begin => tr('Início');
  static String get end => tr('Fim');
  static String get pickIcon => tr('Escolher ícone');
  static String get searchIcons => tr('Buscar ícone…');
  static String get assets => tr('Assets do projeto');
  static String get imageUrl => tr('URL da imagem');

  // Actions
  static String get addAction => tr('Adicionar ação');
  static String get trigger => tr('Gatilho');
  static String get steps => tr('Passos');
  static String get addStep => tr('Adicionar passo');
  static String get stepNavigate => tr('Navegar para página');
  static String get stepBack => tr('Voltar');
  static String get stepSnackbar => tr('Mostrar SnackBar');
  static String get stepDialog => tr('Mostrar diálogo');
  static String get stepUrl => tr('Abrir URL');
  static String get stepPrint => tr('Imprimir no console');
  static String get stepCustom => tr('Código personalizado');
  static String get replaceRoute => tr('Substituir (sem voltar)');
  static String get title => tr('Título');
  static String get message => tr('Mensagem');
  static String get recordShortcut => tr('Clique e pressione as teclas…');
  static String get pageShortcuts => tr('Atalhos de teclado da página');
  static String get addShortcut => tr('Adicionar atalho');
  static String get noActions => tr('Nenhuma ação. Adicione uma ação para responder a cliques.');
  static String get applyAction => tr('Aplicar');
  static String get removeAction => tr('Remover ação');
  static String get invalidCode => tr('Código Dart inválido');
  static String get urlLauncherAdded =>
      tr('url_launcher adicionado ao pubspec.yaml (flutter pub add).');

  // Console
  static String get output => tr('Saída');
  static String get problems => tr('Problemas');
  static String get clear => tr('Limpar');
  static String get noProblems => tr('Nenhum problema.');
  static String get fileHasErrors =>
      tr('Este arquivo tem erros de sintaxe. A edição visual fica bloqueada até corrigir.');
  static String get openBuildFolder => tr('Abrir pasta do build');
  static String get compileErrorsAfterEdit => tr('A última edição gerou erros de compilação.');
  static String get platformMissing =>
      tr('O projeto não tem esta plataforma. Adicione em Configurações do app › Plataformas.');
  static String get editRefused => tr('Edição cancelada: ela geraria código inválido');

  // Canvas
  static String get approxPreview => tr('Prévia aproximada');
  static String get phone => tr('Celular');
  static String get tablet => tr('Tablet');
  static String get desktop => tr('Desktop');
  static String get custom => tr('Personalizado');
  static String get code => tr('Código');

  // Files / watcher
  static String get changedOnDisk => tr('foi alterado fora do Flutteryx.');
  static String get reloadFromDisk => tr('Recarregar do disco');
  static String get keepMine => tr('Manter minhas edições');
  static String get unsavedChangesTitle => tr('Alterações não salvas');
  static String get unsavedChangesBody => tr('Salvar as alterações antes de sair do projeto?');
  static String get discard => tr('Descartar');

  // Settings
  static String get flutterSdk => tr('Flutter SDK');
  static String get detect => tr('Detectar');
  static String get sdkNotFound =>
      tr('Flutter SDK não encontrado. Indique o caminho nas configurações para rodar e compilar.');
  static String get defaultProjectsFolder => tr('Pasta padrão de projetos');
  static String get autoSave => tr('Salvar automaticamente');
  static String get formatOnSave => tr('Formatar ao salvar (arquivos já formatados)');
  static String get defaultDevice => tr('Dispositivo padrão do canvas');
  static String get darkTheme => tr('Tema escuro');
  static String get close => tr('Fechar');
  static String get ok => tr('OK');

  // Dialogs
  static String get quickInsert => tr('Inserir widget (Ctrl+K)');
  static String get quickFind => tr('Buscar página ou widget (Ctrl+P)');
  static String get shortcutsList => tr('Atalhos do editor');
}
