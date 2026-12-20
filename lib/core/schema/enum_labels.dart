import '../../app/i18n.dart';

/// How the panel names an enum value (`TextInputType.emailAddress` → "E-mail");
/// the code keeps the Flutter name. Unknown values show as written.
String enumValueLabel(String? enumType, String value) {
  final pt = enumValuePt(enumType, value);
  return pt == null ? value : tr(pt);
}

/// The Portuguese name of an enum value (the translation key), or null.
String? enumValuePt(String? enumType, String value) => _labels[enumType]?[value] ?? _common[value];

const _common = {'start': 'Início', 'end': 'Fim', 'center': 'Centro', 'none': 'Nenhum'};

const _labels = <String, Map<String, String>>{
  'TextInputType': {
    'text': 'Texto',
    'multiline': 'Várias linhas',
    'number': 'Números',
    'phone': 'Telefone',
    'datetime': 'Data e hora',
    'emailAddress': 'E-mail',
    'url': 'Endereço da web (URL)',
    'visiblePassword': 'Senha visível',
    'name': 'Nome de pessoa',
  },
  'TextCapitalization': {
    'none': 'Nenhuma (como digitado)',
    'sentences': 'Início das frases',
    'words': 'Início de cada palavra',
    'characters': 'Todas as letras',
  },
  'MainAxisAlignment': {
    'start': 'Início',
    'end': 'Fim',
    'center': 'Centro',
    'spaceBetween': 'Espaço entre',
    'spaceAround': 'Espaço ao redor',
    'spaceEvenly': 'Espaço igual',
  },
  'CrossAxisAlignment': {
    'start': 'Início',
    'end': 'Fim',
    'center': 'Centro',
    'stretch': 'Esticar',
    'baseline': 'Linha de base do texto',
  },
  'MainAxisSize': {'min': 'Mínimo (só o conteúdo)', 'max': 'Máximo (todo o espaço)'},
  'TextAlign': {
    'left': 'Esquerda',
    'right': 'Direita',
    'center': 'Centro',
    'justify': 'Justificado',
    'start': 'Início',
    'end': 'Fim',
  },
  'TextOverflow': {
    'clip': 'Cortar',
    'fade': 'Esmaecer',
    'ellipsis': 'Reticências (…)',
    'visible': 'Mostrar tudo',
  },
  'BoxFit': {
    'fill': 'Esticar',
    'contain': 'Caber inteiro',
    'cover': 'Cobrir',
    'fitWidth': 'Caber na largura',
    'fitHeight': 'Caber na altura',
    'none': 'Tamanho original',
    'scaleDown': 'Reduzir se precisar',
  },
  'FontWeight': {
    'w100': 'Fina (100)',
    'w200': 'Extra leve (200)',
    'w300': 'Leve (300)',
    'normal': 'Normal (400)',
    'w500': 'Média (500)',
    'w600': 'Seminegrito (600)',
    'bold': 'Negrito (700)',
    'w800': 'Extra negrito (800)',
    'w900': 'Preta (900)',
  },
  'Axis': {'horizontal': 'Horizontal', 'vertical': 'Vertical'},
  'FlexFit': {'tight': 'Ocupar o espaço', 'loose': 'Até o espaço'},
  'StackFit': {
    'loose': 'Tamanho dos filhos',
    'expand': 'Ocupar tudo',
    'passthrough': 'Repassar ao pai',
  },
  'AutovalidateMode': {
    'disabled': 'Só ao validar',
    'always': 'Sempre',
    'onUserInteraction': 'Ao digitar',
  },
};
