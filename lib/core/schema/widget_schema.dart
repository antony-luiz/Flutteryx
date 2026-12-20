/// Single source of truth for the widgets Flutteryx knows: their slots,
/// editable properties (with type, panel section and Dart codec) and the
/// template inserted from the palette.
library;

import '../../app/i18n.dart';
import '../edits/app_button_codec.dart' show appButtonTemplate;
import '../edits/app_calendar_codec.dart' show appCalendarTemplate;
import '../edits/app_data_table_codec.dart' show appDataTableTemplate;
import '../edits/data_table_codec.dart' show paginatedTableTemplate;
import 'widget_schema_extra.dart';

enum PropType {
  text,

  /// A `DateTime` picked from the page/app values (today, in N days…).
  dateTime,
  number,
  integer,
  boolean,
  enumeration,
  color,
  edgeInsets,
  borderRadius,
  alignment,
  icon,
  image,
  textStyle,
  border,
  boxShadow,
  gradient,
  expression,

  /// `ImageFilter.blur(sigmaX: …, sigmaY: …)` (Sigma X / Sigma Y).
  blur,

  /// Button corners: `RoundedRectangleBorder(borderRadius: BorderRadius.circular(n))`.
  shapeRadius,

  /// `BorderSide(color: …, width: …)`.
  borderSide,

  /// `Size(width, height)`.
  size,

  /// `['A', 'B']`: texts typed one per line (options of a dropdown, tabs…).
  stringList,

  /// `[1, 2.5]`: numbers typed one per line (values of a chart).
  numberList,

  /// One of [PropSpec.enumValues] written as a text (`'bar'`).
  choice,
}

enum PropSection { layout, style, text, actions }

class PropSpec {
  const PropSpec(
    this.name,
    this.type,
    this.label, {
    this.section = PropSection.style,
    this.enumType,
    this.enumValues = const [],
    this.decoration = false,
    this.positionalIndex,
    this.nullable = true,
  });

  /// Dart argument name. For positional arguments this is a display key and
  /// [positionalIndex] is set.
  final String name;
  final PropType type;
  final String label;
  final PropSection section;

  /// For enums: the Dart type (`MainAxisAlignment`) and allowed members.
  final String? enumType;
  final List<String> enumValues;

  /// Container only: the property lives inside `decoration: BoxDecoration()`.
  final bool decoration;
  final int? positionalIndex;
  final bool nullable;

  /// Key used in [LoomNode.props].
  String get key => positionalIndex != null ? '#$positionalIndex' : name;
}

class SlotSpec {
  const SlotSpec(this.name, {this.multi = false, this.builder = false});
  final String name;
  final bool multi;

  /// `itemBuilder: (context, index) => child`.
  final bool builder;
}

enum WidgetCategory { layout, basic, input, scroll, structure, interaction }

class WidgetSpec {
  const WidgetSpec(
    this.name, {
    required this.category,
    required this.template,
    this.slots = const [],
    this.props = const [],
    this.events = const [],
    this.constCtor = true,
    this.icon = 'widgets',
    this.label,
  });

  /// `Container`, `ListView.builder`...
  final String name;

  /// Name shown in the palette and the tree when it isn't [name]
  /// (`BackdropFilter` → Blur, as FlutterFlow calls it).
  final String? label;

  /// Translated (the labels are Portuguese keys).
  String get displayName => label == null ? name : tr(label!);
  final WidgetCategory category;

  /// Source inserted from the palette. Must be valid Dart.
  final String template;
  final List<SlotSpec> slots;
  final List<PropSpec> props;

  /// Callback arguments this widget natively supports (`onPressed`).
  final List<String> events;
  final bool constCtor;
  final String icon;

  SlotSpec? slot(String name) {
    for (final s in slots) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// The slot new children go into.
  SlotSpec? get primarySlot => slots.isEmpty ? null : slots.first;

  PropSpec? prop(String key) {
    for (final p in props) {
      if (p.key == key || p.name == key) return p;
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Shared property groups.

const _mainAxis = PropSpec(
  'mainAxisAlignment',
  PropType.enumeration,
  'Alinhamento principal',
  section: PropSection.layout,
  enumType: 'MainAxisAlignment',
  enumValues: ['start', 'end', 'center', 'spaceBetween', 'spaceAround', 'spaceEvenly'],
);
const _crossAxis = PropSpec(
  'crossAxisAlignment',
  PropType.enumeration,
  'Alinhamento cruzado',
  section: PropSection.layout,
  enumType: 'CrossAxisAlignment',
  enumValues: ['start', 'end', 'center', 'stretch', 'baseline'],
);
const _mainAxisSize = PropSpec(
  'mainAxisSize',
  PropType.enumeration,
  'Tamanho no eixo',
  section: PropSection.layout,
  enumType: 'MainAxisSize',
  enumValues: ['min', 'max'],
);
const _spacing = PropSpec('spacing', PropType.number, 'Espaçamento', section: PropSection.layout);
const _width = PropSpec('width', PropType.number, 'Largura', section: PropSection.layout);
const _height = PropSpec('height', PropType.number, 'Altura', section: PropSection.layout);
const _padding = PropSpec('padding', PropType.edgeInsets, 'Padding', section: PropSection.layout);
const _margin = PropSpec('margin', PropType.edgeInsets, 'Margem', section: PropSection.layout);
const _alignment = PropSpec(
  'alignment',
  PropType.alignment,
  'Alinhamento',
  section: PropSection.layout,
);
const _color = PropSpec('color', PropType.color, 'Cor');
const _flex = PropSpec('flex', PropType.integer, 'Flex', section: PropSection.layout);
const _scrollDirection = PropSpec(
  'scrollDirection',
  PropType.enumeration,
  'Direção',
  section: PropSection.layout,
  enumType: 'Axis',
  enumValues: ['vertical', 'horizontal'],
);
const _buttonStyle = PropSpec('style', PropType.expression, 'Estilo (ButtonStyle)');
const _buttonBg = PropSpec('style.backgroundColor', PropType.color, 'Cor de fundo');
const _buttonFg = PropSpec('style.foregroundColor', PropType.color, 'Cor do conteúdo');

/// FlutterFlow's button settings, natively in `X.styleFrom(...)`.
const _buttonLook = [
  _buttonBg,
  _buttonFg,
  PropSpec('style.overlayColor', PropType.color, 'Cor ao passar o mouse'),
  PropSpec('style.shape', PropType.shapeRadius, 'Raio da borda'),
  PropSpec('style.side', PropType.borderSide, 'Borda'),
  PropSpec('style.elevation', PropType.number, 'Elevação'),
  PropSpec('style.padding', PropType.edgeInsets, 'Padding interno'),
  PropSpec('style.minimumSize', PropType.size, 'Tamanho mínimo'),
  _buttonStyle,
];
const _textAlign = PropSpec(
  'textAlign',
  PropType.enumeration,
  'Alinhamento do texto',
  section: PropSection.text,
  enumType: 'TextAlign',
  enumValues: ['left', 'right', 'center', 'justify', 'start', 'end'],
);

const _buttonEvents = ['onPressed', 'onLongPress'];
const _tapEvents = ['onTap', 'onDoubleTap', 'onLongPress'];

// ---------------------------------------------------------------------------

/// Every widget the editor knows: the ones below plus [extraWidgetSpecs].
final List<WidgetSpec> widgetSpecs = [..._coreWidgetSpecs, ...extraWidgetSpecs];

const List<WidgetSpec> _coreWidgetSpecs = [
  // Layout
  WidgetSpec(
    'Container',
    category: WidgetCategory.layout,
    icon: 'crop_square',
    template: 'Container(width: 100, height: 100, color: Colors.blue)',
    slots: [SlotSpec('child')],
    constCtor: false,
    props: [
      _width,
      _height,
      _padding,
      _margin,
      _alignment,
      PropSpec('color', PropType.color, 'Cor', decoration: true),
      PropSpec('borderRadius', PropType.borderRadius, 'Raio da borda', decoration: true),
      PropSpec('border', PropType.border, 'Borda', decoration: true),
      PropSpec('boxShadow', PropType.boxShadow, 'Sombra', decoration: true),
      PropSpec('gradient', PropType.gradient, 'Gradiente', decoration: true),
    ],
  ),
  WidgetSpec(
    'Row',
    label: 'Linha (Row)',
    category: WidgetCategory.layout,
    icon: 'view_column',
    template: 'Row(children: [])',
    slots: [SlotSpec('children', multi: true)],
    props: [_mainAxis, _crossAxis, _mainAxisSize, _spacing],
  ),
  WidgetSpec(
    'Column',
    label: 'Coluna (Column)',
    category: WidgetCategory.layout,
    icon: 'view_agenda',
    template: 'Column(children: [])',
    slots: [SlotSpec('children', multi: true)],
    props: [_mainAxis, _crossAxis, _mainAxisSize, _spacing],
  ),
  WidgetSpec(
    'Stack',
    label: 'Pilha (Stack)',
    category: WidgetCategory.layout,
    icon: 'layers',
    template: 'Stack(children: [])',
    slots: [SlotSpec('children', multi: true)],
    props: [
      PropSpec('alignment', PropType.alignment, 'Alinhamento', section: PropSection.layout),
      PropSpec(
        'fit',
        PropType.enumeration,
        'Ajuste',
        section: PropSection.layout,
        enumType: 'StackFit',
        enumValues: ['loose', 'expand', 'passthrough'],
      ),
    ],
  ),
  WidgetSpec(
    'Positioned',
    label: 'Posicionado',
    category: WidgetCategory.layout,
    icon: 'open_with',
    template: 'Positioned(top: 0, left: 0, child: SizedBox())',
    slots: [SlotSpec('child')],
    props: [
      PropSpec('top', PropType.number, 'Topo', section: PropSection.layout),
      PropSpec('left', PropType.number, 'Esquerda', section: PropSection.layout),
      PropSpec('right', PropType.number, 'Direita', section: PropSection.layout),
      PropSpec('bottom', PropType.number, 'Base', section: PropSection.layout),
      _width,
      _height,
    ],
  ),
  WidgetSpec(
    'Padding',
    category: WidgetCategory.layout,
    icon: 'padding',
    template: 'Padding(padding: EdgeInsets.all(8))',
    slots: [SlotSpec('child')],
    props: [
      PropSpec(
        'padding',
        PropType.edgeInsets,
        'Padding',
        section: PropSection.layout,
        nullable: false,
      ),
    ],
  ),
  WidgetSpec(
    'Center',
    label: 'Centralizar',
    category: WidgetCategory.layout,
    icon: 'filter_center_focus',
    template: 'Center()',
    slots: [SlotSpec('child')],
  ),
  WidgetSpec(
    'Align',
    label: 'Alinhar',
    category: WidgetCategory.layout,
    icon: 'format_align_center',
    template: 'Align(alignment: Alignment.center)',
    slots: [SlotSpec('child')],
    props: [_alignment],
  ),
  WidgetSpec(
    'SizedBox',
    label: 'Caixa de tamanho fixo',
    category: WidgetCategory.layout,
    icon: 'aspect_ratio',
    template: 'SizedBox(width: 16, height: 16)',
    slots: [SlotSpec('child')],
    props: [_width, _height],
  ),
  WidgetSpec(
    'Expanded',
    category: WidgetCategory.layout,
    icon: 'unfold_more',
    template: 'Expanded(child: SizedBox())',
    slots: [SlotSpec('child')],
    props: [_flex],
  ),
  WidgetSpec(
    'Flexible',
    category: WidgetCategory.layout,
    icon: 'unfold_less',
    template: 'Flexible(child: SizedBox())',
    slots: [SlotSpec('child')],
    props: [
      _flex,
      PropSpec(
        'fit',
        PropType.enumeration,
        'Ajuste',
        section: PropSection.layout,
        enumType: 'FlexFit',
        enumValues: ['loose', 'tight'],
      ),
    ],
  ),
  WidgetSpec(
    'Spacer',
    label: 'Espaçador',
    category: WidgetCategory.layout,
    icon: 'space_bar',
    template: 'Spacer()',
    props: [_flex],
  ),
  WidgetSpec(
    'Wrap',
    label: 'Quebra de linha (Wrap)',
    category: WidgetCategory.layout,
    icon: 'wrap_text',
    template: 'Wrap(spacing: 8, runSpacing: 8, children: [])',
    slots: [SlotSpec('children', multi: true)],
    props: [
      PropSpec('spacing', PropType.number, 'Espaçamento', section: PropSection.layout),
      PropSpec(
        'runSpacing',
        PropType.number,
        'Espaçamento entre linhas',
        section: PropSection.layout,
      ),
      _scrollDirection,
    ],
  ),
  WidgetSpec(
    'Card',
    category: WidgetCategory.layout,
    icon: 'credit_card',
    template: 'Card(child: Padding(padding: EdgeInsets.all(16), child: Text(\'Card\')))',
    slots: [SlotSpec('child')],
    props: [_color, PropSpec('elevation', PropType.number, 'Elevação'), _margin],
  ),
  WidgetSpec(
    'Divider',
    label: 'Divisor',
    category: WidgetCategory.layout,
    icon: 'horizontal_rule',
    template: 'Divider()',
    props: [_height, PropSpec('thickness', PropType.number, 'Espessura'), _color],
  ),
  WidgetSpec(
    'AspectRatio',
    label: 'Proporção',
    category: WidgetCategory.layout,
    icon: 'crop',
    template: 'AspectRatio(aspectRatio: 16 / 9)',
    slots: [SlotSpec('child')],
    props: [
      PropSpec(
        'aspectRatio',
        PropType.number,
        'Proporção',
        section: PropSection.layout,
        nullable: false,
      ),
    ],
  ),

  // Basic
  WidgetSpec(
    'Text',
    label: 'Texto',
    category: WidgetCategory.basic,
    icon: 'text_fields',
    template: "Text('Texto')",
    props: [
      PropSpec(
        'data',
        PropType.text,
        'Texto',
        section: PropSection.text,
        positionalIndex: 0,
        nullable: false,
      ),
      PropSpec('style', PropType.textStyle, 'Estilo', section: PropSection.text),
      _textAlign,
      PropSpec('maxLines', PropType.integer, 'Máx. linhas', section: PropSection.text),
      PropSpec(
        'overflow',
        PropType.enumeration,
        'Overflow',
        section: PropSection.text,
        enumType: 'TextOverflow',
        enumValues: ['clip', 'fade', 'ellipsis', 'visible'],
      ),
    ],
  ),
  WidgetSpec(
    'RichText',
    label: 'Texto com estilos',
    category: WidgetCategory.basic,
    icon: 'format_color_text',
    template: "RichText(text: TextSpan(text: 'Rich ', children: [TextSpan(text: 'text', style: TextStyle(fontWeight: FontWeight.bold))]))",
    constCtor: false,
    props: [
      PropSpec('text', PropType.expression, 'TextSpan', section: PropSection.text),
      _textAlign,
    ],
  ),
  WidgetSpec(
    'Icon',
    label: 'Ícone',
    category: WidgetCategory.basic,
    icon: 'star',
    template: 'Icon(Icons.star)',
    props: [
      PropSpec('icon', PropType.icon, 'Ícone', positionalIndex: 0),
      PropSpec('size', PropType.number, 'Tamanho'),
      _color,
    ],
  ),
  WidgetSpec(
    'FaIcon',
    category: WidgetCategory.basic,
    icon: 'flag',
    template: 'FaIcon(FontAwesomeIcons.star)',
    props: [
      PropSpec('icon', PropType.icon, 'Ícone', positionalIndex: 0),
      PropSpec('size', PropType.number, 'Tamanho'),
      _color,
    ],
  ),
  WidgetSpec(
    'Image.network',
    label: 'Imagem',
    category: WidgetCategory.basic,
    icon: 'image',
    template: "Image.network('https://picsum.photos/400/300', fit: BoxFit.cover)",
    constCtor: false,
    props: [
      PropSpec('src', PropType.image, 'Endereço (URL)', positionalIndex: 0),
      _width,
      _height,
      PropSpec(
        'fit',
        PropType.enumeration,
        'Ajuste',
        enumType: 'BoxFit',
        enumValues: ['contain', 'cover', 'fill', 'fitWidth', 'fitHeight', 'none', 'scaleDown'],
      ),
    ],
  ),
  WidgetSpec(
    'Image.asset',
    label: 'Imagem',
    category: WidgetCategory.basic,
    icon: 'photo',
    template: "Image.asset('assets/images/image.png')",
    constCtor: false,
    props: [
      PropSpec('name', PropType.image, 'Arquivo', positionalIndex: 0),
      _width,
      _height,
      PropSpec(
        'fit',
        PropType.enumeration,
        'Ajuste',
        enumType: 'BoxFit',
        enumValues: ['contain', 'cover', 'fill', 'fitWidth', 'fitHeight', 'none', 'scaleDown'],
      ),
    ],
  ),
  WidgetSpec(
    'CircleAvatar',
    category: WidgetCategory.basic,
    icon: 'account_circle',
    template: "CircleAvatar(radius: 24, child: Text('A'))",
    slots: [SlotSpec('child')],
    props: [
      PropSpec('radius', PropType.number, 'Raio'),
      PropSpec('backgroundColor', PropType.color, 'Cor de fundo'),
    ],
  ),
  WidgetSpec(
    'Placeholder',
    label: 'Marcador de lugar',
    category: WidgetCategory.basic,
    icon: 'crop_free',
    template: 'Placeholder(fallbackHeight: 100)',
    props: [
      PropSpec('fallbackHeight', PropType.number, 'Altura', section: PropSection.layout),
      PropSpec('color', PropType.color, 'Cor'),
    ],
  ),

  // Buttons & input
  WidgetSpec(
    'ElevatedButton',
    category: WidgetCategory.input,
    icon: 'smart_button',
    template: "ElevatedButton(onPressed: () {}, child: Text('Botão'))",
    slots: [SlotSpec('child')],
    events: _buttonEvents,
    props: _buttonLook,
  ),
  WidgetSpec(
    'FilledButton',
    category: WidgetCategory.input,
    icon: 'smart_button',
    template: "FilledButton(onPressed: () {}, child: Text('Botão'))",
    slots: [SlotSpec('child')],
    events: _buttonEvents,
    props: _buttonLook,
  ),
  WidgetSpec(
    'OutlinedButton',
    category: WidgetCategory.input,
    icon: 'check_box_outline_blank',
    template: "OutlinedButton(onPressed: () {}, child: Text('Botão'))",
    slots: [SlotSpec('child')],
    events: _buttonEvents,
    props: _buttonLook,
  ),
  WidgetSpec(
    'TextButton',
    category: WidgetCategory.input,
    icon: 'title',
    template: "TextButton(onPressed: () {}, child: Text('Botão'))",
    slots: [SlotSpec('child')],
    events: _buttonEvents,
    props: _buttonLook,
  ),
  // The one button of Adicionar: hover colors and border, a spinner while
  // the click runs (lib/widgets/app_button.dart, plain Flutter).
  WidgetSpec(
    'AppButton',
    label: 'Botão',
    category: WidgetCategory.input,
    icon: 'smart_button',
    template: appButtonTemplate,
    constCtor: false,
    slots: [SlotSpec('icon')],
    events: ['onPressed'],
    props: [
      PropSpec('text', PropType.text, 'Texto', section: PropSection.text, nullable: false),
      PropSpec('color', PropType.color, 'Cor de fundo'),
      PropSpec('textColor', PropType.color, 'Cor do texto'),
      PropSpec('hoverColor', PropType.color, 'Cor de fundo ao passar o mouse'),
      PropSpec('hoverTextColor', PropType.color, 'Cor do texto ao passar o mouse'),
      PropSpec('borderColor', PropType.color, 'Cor da borda'),
      PropSpec('hoverBorderColor', PropType.color, 'Cor da borda ao passar o mouse'),
      PropSpec('borderWidth', PropType.number, 'Largura da borda'),
      PropSpec('borderRadius', PropType.number, 'Raio da borda'),
      PropSpec('width', PropType.number, 'Largura', section: PropSection.layout),
      PropSpec('height', PropType.number, 'Altura', section: PropSection.layout),
      PropSpec('elevation', PropType.number, 'Elevação'),
      PropSpec('fontSize', PropType.number, 'Tamanho do texto', section: PropSection.text),
      PropSpec('iconSize', PropType.number, 'Tamanho do ícone'),
      PropSpec('showLoading', PropType.boolean, 'Carregando ao clicar'),
    ],
  ),
  // Buttons with an icon and a label (FlutterFlow's button with icon).
  WidgetSpec(
    'FilledButton.icon',
    label: 'FilledButton + ícone',
    category: WidgetCategory.input,
    icon: 'smart_button',
    template: "FilledButton.icon(onPressed: () {}, icon: Icon(Icons.add), label: Text('Botão'))",
    slots: [SlotSpec('icon'), SlotSpec('label')],
    events: _buttonEvents,
    props: _buttonLook,
  ),
  WidgetSpec(
    'OutlinedButton.icon',
    label: 'OutlinedButton + ícone',
    category: WidgetCategory.input,
    icon: 'check_box_outline_blank',
    template: "OutlinedButton.icon(onPressed: () {}, icon: Icon(Icons.add), label: Text('Botão'))",
    slots: [SlotSpec('icon'), SlotSpec('label')],
    events: _buttonEvents,
    props: _buttonLook,
  ),
  WidgetSpec(
    'IconButton',
    category: WidgetCategory.input,
    icon: 'touch_app',
    template: 'IconButton(onPressed: () {}, icon: Icon(Icons.favorite))',
    slots: [SlotSpec('icon')],
    events: ['onPressed'],
    props: [
      PropSpec('iconSize', PropType.number, 'Tamanho'),
      PropSpec('color', PropType.color, 'Cor'),
      PropSpec('tooltip', PropType.text, 'Dica', section: PropSection.text),
    ],
  ),
  WidgetSpec(
    'FloatingActionButton',
    label: 'Botão flutuante',
    category: WidgetCategory.input,
    icon: 'add_circle',
    template: 'FloatingActionButton(onPressed: () {}, child: Icon(Icons.add))',
    slots: [SlotSpec('child')],
    events: ['onPressed'],
    props: [
      PropSpec('backgroundColor', PropType.color, 'Cor de fundo'),
      PropSpec('foregroundColor', PropType.color, 'Cor do conteúdo'),
      PropSpec('tooltip', PropType.text, 'Dica', section: PropSection.text),
    ],
  ),
  WidgetSpec(
    'TextField',
    label: 'Campo de texto',
    category: WidgetCategory.input,
    icon: 'edit',
    template:
        "TextField(decoration: InputDecoration(labelText: 'Rótulo', hintText: 'Digite aqui'))",
    events: ['onChanged', 'onSubmitted'],
    props: _textFieldProps,
  ),
  WidgetSpec(
    'Form',
    label: 'Formulário',
    category: WidgetCategory.input,
    icon: 'assignment',
    template:
        'Form(autovalidateMode: AutovalidateMode.disabled, child: Column(mainAxisSize: '
        "MainAxisSize.min, children: [TextFormField(decoration: InputDecoration(labelText: "
        "'Campo'), validator: (value) => value == null || value.isEmpty ? 'Campo obrigatório' "
        ': null)]))',
    slots: [SlotSpec('child')],
    props: [
      PropSpec(
        'autovalidateMode',
        PropType.enumeration,
        'Validar ao digitar',
        enumType: 'AutovalidateMode',
        enumValues: ['disabled', 'always', 'onUserInteraction'],
      ),
    ],
  ),
  WidgetSpec(
    'TextFormField',
    label: 'Campo de texto',
    category: WidgetCategory.input,
    icon: 'edit',
    // FlutterFlow's TextField: validates inside a Form, initial text in its
    // controller.
    template:
        "TextFormField(decoration: InputDecoration(labelText: 'Rótulo', hintText: 'Digite aqui'))",
    events: ['onChanged', 'onFieldSubmitted'],
    props: _textFieldProps,
  ),
  WidgetSpec(
    'Checkbox',
    label: 'Caixa de seleção',
    category: WidgetCategory.input,
    icon: 'check_box',
    template: 'Checkbox(value: false, onChanged: (value) {})',
    events: ['onChanged'],
    props: [PropSpec('value', PropType.boolean, 'Marcado')],
  ),
  WidgetSpec(
    'Switch',
    label: 'Chave liga/desliga',
    category: WidgetCategory.input,
    icon: 'toggle_on',
    template: 'Switch(value: true, onChanged: (value) {})',
    events: ['onChanged'],
    props: [PropSpec('value', PropType.boolean, 'Ligado')],
  ),
  WidgetSpec(
    'Slider',
    label: 'Controle deslizante',
    category: WidgetCategory.input,
    icon: 'tune',
    template: 'Slider(value: 0.5, onChanged: (value) {})',
    events: ['onChanged'],
    props: [
      PropSpec('value', PropType.number, 'Valor'),
      PropSpec('min', PropType.number, 'Mínimo'),
      PropSpec('max', PropType.number, 'Máximo'),
    ],
  ),
  WidgetSpec(
    'DropdownButton',
    label: 'Lista suspensa (simples)',
    category: WidgetCategory.input,
    icon: 'arrow_drop_down_circle',
    template: "DropdownButton<String>(value: 'A', items: [DropdownMenuItem(value: 'A', child: Text('A')), DropdownMenuItem(value: 'B', child: Text('B'))], onChanged: (value) {})",
    slots: [SlotSpec('items', multi: true)],
    events: ['onChanged'],
    constCtor: false,
  ),

  // Scroll & lists
  WidgetSpec(
    'SingleChildScrollView',
    label: 'Área com rolagem',
    category: WidgetCategory.scroll,
    icon: 'swap_vert',
    template: 'SingleChildScrollView(child: Column(children: []))',
    slots: [SlotSpec('child')],
    props: [_scrollDirection, _padding],
  ),
  WidgetSpec(
    'ListView',
    category: WidgetCategory.scroll,
    icon: 'list',
    template: 'ListView(children: [])',
    slots: [SlotSpec('children', multi: true)],
    props: [_scrollDirection, _padding, PropSpec('shrinkWrap', PropType.boolean, 'Shrink wrap')],
  ),
  // The one list of Adicionar: items built from a count or a list.
  WidgetSpec(
    'ListView.builder',
    label: 'Lista',
    category: WidgetCategory.scroll,
    icon: 'format_list_numbered',
    template:
        'ListView.builder(padding: EdgeInsets.zero, shrinkWrap: true, itemCount: 3, '
        "itemBuilder: (context, index) => ListTile(title: Text('Item')))",
    slots: [SlotSpec('itemBuilder', builder: true)],
    constCtor: false,
    props: [
      PropSpec('itemCount', PropType.integer, 'Quantidade de itens', section: PropSection.layout),
      _scrollDirection,
      _padding,
      PropSpec('shrinkWrap', PropType.boolean, 'Shrink wrap'),
    ],
  ),
  WidgetSpec(
    'GridView.count',
    label: 'Grade',
    category: WidgetCategory.scroll,
    icon: 'grid_view',
    template: 'GridView.count(crossAxisCount: 2, children: [])',
    slots: [SlotSpec('children', multi: true)],
    constCtor: false,
    props: [
      PropSpec(
        'crossAxisCount',
        PropType.integer,
        'Colunas',
        section: PropSection.layout,
        nullable: false,
      ),
      PropSpec(
        'mainAxisSpacing',
        PropType.number,
        'Espaçamento principal',
        section: PropSection.layout,
      ),
      PropSpec(
        'crossAxisSpacing',
        PropType.number,
        'Espaçamento cruzado',
        section: PropSection.layout,
      ),
      PropSpec(
        'childAspectRatio',
        PropType.number,
        'Proporção dos itens',
        section: PropSection.layout,
      ),
      _scrollDirection,
      _padding,
      PropSpec('shrinkWrap', PropType.boolean, 'Shrink wrap'),
    ],
  ),
  WidgetSpec(
    'PageView',
    label: 'Páginas deslizantes',
    category: WidgetCategory.scroll,
    icon: 'view_carousel',
    template: 'PageView(children: [])',
    slots: [SlotSpec('children', multi: true)],
    constCtor: false,
    props: [_scrollDirection],
  ),
  // The table of Adicionar (lib/widgets/app_data_table.dart, plain
  // Flutter): columns, rows from a list or a database table, colors, sizes.
  WidgetSpec(
    'AppDataTable',
    label: 'Tabela',
    category: WidgetCategory.basic,
    icon: 'table_chart',
    template: appDataTableTemplate,
    constCtor: false,
    events: ['onRowTap'],
    props: [
      PropSpec('rowsPerPage', PropType.integer, 'Linhas por página'),
      PropSpec('showPagination', PropType.boolean, 'Paginação'),
      PropSpec('backgroundColor', PropType.color, 'Cor de fundo'),
      PropSpec('headerColor', PropType.color, 'Cor do cabeçalho'),
      PropSpec('headerTextColor', PropType.color, 'Cor do texto do cabeçalho'),
      PropSpec('textColor', PropType.color, 'Cor do texto'),
      PropSpec('stripeColor', PropType.color, 'Cor das linhas alternadas'),
      PropSpec('hoverColor', PropType.color, 'Cor ao passar o mouse'),
      PropSpec('borderColor', PropType.color, 'Cor da borda'),
      PropSpec('dividerColor', PropType.color, 'Cor das divisórias'),
      PropSpec('showDividers', PropType.boolean, 'Divisórias entre linhas'),
      PropSpec('borderWidth', PropType.number, 'Largura da borda'),
      PropSpec('borderRadius', PropType.number, 'Raio da borda'),
      PropSpec('headerHeight', PropType.number, 'Altura do cabeçalho', section: PropSection.layout),
      PropSpec('rowHeight', PropType.number, 'Altura da linha', section: PropSection.layout),
      PropSpec(
        'columnSpacing',
        PropType.number,
        'Espaço entre colunas',
        section: PropSection.layout,
      ),
      PropSpec(
        'horizontalPadding',
        PropType.number,
        'Espaço nas laterais',
        section: PropSection.layout,
      ),
      PropSpec('fontSize', PropType.number, 'Tamanho do texto', section: PropSection.text),
      PropSpec(
        'headerFontSize',
        PropType.number,
        'Tamanho do texto do cabeçalho',
        section: PropSection.text,
      ),
      PropSpec('headerBold', PropType.boolean, 'Cabeçalho em negrito', section: PropSection.text),
      PropSpec('emptyText', PropType.text, 'Texto sem registros', section: PropSection.text),
      PropSpec('scrollRows', PropType.boolean, 'Rolar só as linhas (cabeçalho fixo)'),
      PropSpec(
        'rowsHeight',
        PropType.number,
        'Altura da área das linhas',
        section: PropSection.layout,
      ),
    ],
  ),
  // The calendar of Adicionar (lib/widgets/app_calendar.dart, plain Flutter).
  WidgetSpec(
    'AppCalendar',
    label: 'Calendário',
    category: WidgetCategory.input,
    icon: 'calendar_month',
    template: appCalendarTemplate,
    constCtor: false,
    events: ['onDateSelected'],
    props: [
      PropSpec('width', PropType.number, 'Largura', section: PropSection.layout),
      PropSpec('daySize', PropType.number, 'Tamanho do dia', section: PropSection.layout),
      PropSpec('padding', PropType.number, 'Espaço interno', section: PropSection.layout),
      PropSpec('backgroundColor', PropType.color, 'Cor de fundo'),
      PropSpec('headerColor', PropType.color, 'Cor do cabeçalho'),
      PropSpec('headerTextColor', PropType.color, 'Cor do mês'),
      PropSpec('textColor', PropType.color, 'Cor dos dias'),
      PropSpec('weekdayColor', PropType.color, 'Cor dos dias da semana'),
      PropSpec('weekendColor', PropType.color, 'Cor do fim de semana'),
      PropSpec('selectedColor', PropType.color, 'Cor do dia selecionado'),
      PropSpec('selectedTextColor', PropType.color, 'Cor do texto selecionado'),
      PropSpec('todayColor', PropType.color, 'Cor do contorno de hoje'),
      PropSpec('borderColor', PropType.color, 'Cor da borda'),
      PropSpec('borderWidth', PropType.number, 'Largura da borda'),
      PropSpec('borderRadius', PropType.number, 'Raio da borda'),
      PropSpec('dayRadius', PropType.number, 'Arredondamento do dia'),
      PropSpec('elevation', PropType.number, 'Elevação'),
      PropSpec('showOutsideDays', PropType.boolean, 'Mostrar dias de outros meses'),
      PropSpec('highlightToday', PropType.boolean, 'Destacar hoje'),
      PropSpec('fontSize', PropType.number, 'Tamanho do texto', section: PropSection.text),
      PropSpec('headerFontSize', PropType.number, 'Tamanho do mês', section: PropSection.text),
      PropSpec('initialDate', PropType.dateTime, 'Data inicial'),
      PropSpec('firstDate', PropType.dateTime, 'Primeira data'),
      PropSpec('lastDate', PropType.dateTime, 'Última data'),
    ],
  ),
  // Native data table (no package): columns, pages, data from a list.
  WidgetSpec(
    'PaginatedDataTable',
    label: 'Tabela paginada',
    category: WidgetCategory.basic,
    icon: 'table_chart',
    template: paginatedTableTemplate,
    constCtor: false,
    slots: [SlotSpec('header')],
    props: [
      PropSpec('rowsPerPage', PropType.integer, 'Linhas por página', nullable: false),
      PropSpec('source.rows', PropType.expression, 'Dados (lista)'),
      PropSpec('showFirstLastButtons', PropType.boolean, 'Botões de primeira/última página'),
      PropSpec('columnSpacing', PropType.number, 'Espaço entre colunas'),
      PropSpec('dataRowMinHeight', PropType.number, 'Altura mínima da linha'),
    ],
  ),
  WidgetSpec(
    'ListTile',
    label: 'Item de lista',
    category: WidgetCategory.scroll,
    icon: 'view_list',
    template:
        "ListTile(leading: Icon(Icons.person), title: Text('Título'), subtitle: Text('Subtítulo'))",
    slots: [SlotSpec('title'), SlotSpec('subtitle'), SlotSpec('leading'), SlotSpec('trailing')],
    events: _tapEvents,
    props: [
      PropSpec('dense', PropType.boolean, 'Compacto'),
      PropSpec('tileColor', PropType.color, 'Cor de fundo'),
    ],
  ),

  // Structure
  WidgetSpec(
    'Scaffold',
    category: WidgetCategory.structure,
    icon: 'web_asset',
    template: "Scaffold(appBar: AppBar(title: Text('Página')), body: Center())",
    slots: [
      SlotSpec('body'),
      SlotSpec('appBar'),
      SlotSpec('floatingActionButton'),
      SlotSpec('bottomNavigationBar'),
      SlotSpec('drawer'),
      SlotSpec('endDrawer'),
    ],
    props: [PropSpec('backgroundColor', PropType.color, 'Cor de fundo')],
  ),
  WidgetSpec(
    'AppBar',
    label: 'Barra superior',
    category: WidgetCategory.structure,
    icon: 'web',
    template: "AppBar(title: Text('Título'))",
    slots: [SlotSpec('title'), SlotSpec('leading'), SlotSpec('actions', multi: true)],
    props: [
      PropSpec('backgroundColor', PropType.color, 'Cor de fundo'),
      PropSpec('foregroundColor', PropType.color, 'Cor do conteúdo'),
      PropSpec('centerTitle', PropType.boolean, 'Centralizar título'),
      PropSpec('elevation', PropType.number, 'Elevação'),
    ],
  ),
  WidgetSpec(
    'BottomNavigationBar',
    label: 'Barra de navegação inferior',
    category: WidgetCategory.structure,
    icon: 'menu',
    constCtor: false,
    template: "BottomNavigationBar(items: [BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Início'), BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Ajustes')])",
    slots: [SlotSpec('items', multi: true)],
    events: ['onTap'],
    props: [
      PropSpec('currentIndex', PropType.integer, 'Índice atual'),
      PropSpec('backgroundColor', PropType.color, 'Cor de fundo'),
      PropSpec('selectedItemColor', PropType.color, 'Cor selecionada'),
    ],
  ),
  WidgetSpec(
    'BottomNavigationBarItem',
    category: WidgetCategory.structure,
    icon: 'label',
    template: "BottomNavigationBarItem(icon: Icon(Icons.circle), label: 'Item')",
    slots: [SlotSpec('icon')],
    props: [PropSpec('label', PropType.text, 'Rótulo', section: PropSection.text)],
  ),
  WidgetSpec(
    'Drawer',
    label: 'Menu lateral',
    category: WidgetCategory.structure,
    icon: 'menu_open',
    template: 'Drawer(child: ListView(children: []))',
    slots: [SlotSpec('child')],
    props: [PropSpec('backgroundColor', PropType.color, 'Cor de fundo')],
  ),
  WidgetSpec(
    'SafeArea',
    category: WidgetCategory.structure,
    icon: 'security',
    template: 'SafeArea(child: SizedBox())',
    slots: [SlotSpec('child')],
  ),

  // Interaction
  WidgetSpec(
    'GestureDetector',
    label: 'Detector de gestos',
    category: WidgetCategory.interaction,
    icon: 'pan_tool',
    template: 'GestureDetector(onTap: () {})',
    constCtor: false,
    slots: [SlotSpec('child')],
    events: _tapEvents,
  ),
  WidgetSpec(
    'InkWell',
    label: 'Área clicável',
    category: WidgetCategory.interaction,
    icon: 'ads_click',
    template: 'InkWell(onTap: () {})',
    slots: [SlotSpec('child')],
    events: _tapEvents,
    props: [PropSpec('borderRadius', PropType.borderRadius, 'Raio')],
  ),
  WidgetSpec(
    'Visibility',
    category: WidgetCategory.interaction,
    icon: 'visibility',
    template: 'Visibility(visible: true, child: SizedBox())',
    slots: [SlotSpec('child')],
    props: [PropSpec('visible', PropType.boolean, 'Visível')],
  ),
  // FlutterFlow's "Blur": the backdrop blurred, clipped to rounded corners.
  WidgetSpec(
    'BackdropFilter',
    label: 'Blur',
    category: WidgetCategory.layout,
    icon: 'blur_on',
    template:
        'ClipRRect(borderRadius: BorderRadius.circular(0), child: BackdropFilter('
        'filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2), child: SizedBox()))',
    constCtor: false,
    slots: [SlotSpec('child')],
    props: [PropSpec('filter', PropType.blur, 'Blur', nullable: false)],
  ),
  WidgetSpec(
    'Opacity',
    category: WidgetCategory.interaction,
    icon: 'opacity',
    template: 'Opacity(opacity: 0.5, child: SizedBox())',
    slots: [SlotSpec('child')],
    props: [PropSpec('opacity', PropType.number, 'Opacidade', nullable: false)],
  ),
  WidgetSpec(
    'CallbackShortcuts',
    category: WidgetCategory.interaction,
    icon: 'keyboard',
    template: 'CallbackShortcuts(bindings: {}, child: SizedBox())',
    slots: [SlotSpec('child')],
  ),
  WidgetSpec(
    'Focus',
    category: WidgetCategory.interaction,
    icon: 'center_focus_strong',
    template: 'Focus(autofocus: true, child: SizedBox())',
    slots: [SlotSpec('child')],
    props: [PropSpec('autofocus', PropType.boolean, 'Foco automático')],
  ),
];

final Map<String, WidgetSpec> _byName = {for (final s in widgetSpecs) s.name: s};

WidgetSpec? specFor(String type) => _byName[type];

/// Widgets shown in the palette (structure helpers excluded).
List<WidgetSpec> get paletteSpecs => widgetSpecs
    .where(
      (s) => !const {
        'BottomNavigationBarItem',
        // "Campo de texto" is the TextFormField (validates in a Form); the
        // Form wraps fields ("Envolver com" / the field's Validação).
        'TextField',
        'Form',
        'FaIcon',
        'CallbackShortcuts',
        'Focus',
        'Opacity',
        'Visibility',
        // Set on the widget itself, like FlutterFlow (hidden wrappers).
        'Padding',
        'Expanded',
        'Flexible',
        'SafeArea',
        // One complete list and one complete button (AppButton).
        'ListView',
        // One complete table (AppDataTable).
        'PaginatedDataTable',
        'ElevatedButton',
        'FilledButton',
        'OutlinedButton',
        'TextButton',
        'FilledButton.icon',
        'OutlinedButton.icon',
        // One image (its panel switches between a URL and an app file).
        'Image.asset',
        // "Lista suspensa" is the complete one (AppDropdown).
        'DropdownButton',
        // Not offered: a Container does the Card, the button its icon, and
        // the image's "Circular" switch the avatar. Still edited where a
        // project has them.
        'ClipOval',
        // One entry whose look switches in the panel ("Tipo"): the other
        // kinds are reached from there.
        'VerticalDivider',
        'LinearProgressIndicator',
        'SelectableText',
        'CheckboxListTile',
        'SwitchListTile',
        // The carousel does it (one slide at full width).
        'PageView',
        // Options of every widget in the panel instead: actions, "Alinhamento
        // no pai", "Mais opções" (Dica, Cursor, Proporção, posição na Pilha,
        // cantos da imagem, encolher o texto).
        'GestureDetector',
        'InkWell',
        'Center',
        'Align',
        'ClipRRect',
        'Tooltip',
        'MouseRegion',
        'FittedBox',
        'AspectRatio',
        'Positioned',
        // "Mais opções" too: Girar, Ampliar / reduzir, Zoom com os dedos.
        'Transform.rotate',
        'Transform.scale',
        'InteractiveViewer',
        // Bottom navigation is not offered (removed on request); kept
        // editable where a project has one.
        'BottomNavigationBar',
        // Removed on request, kept editable where a project has them: the
        // Text's style does the rich text, a Column with an icon, texts and a
        // button the empty state, a Row the list item, and the Row/Column
        // "Rolar" switch the scroll view.
        'RichText',
        'AppEmptyState',
        'ListTile',
        'SingleChildScrollView',
        'AppRatingBar',
        'Badge',
        // The page itself; and a placeholder an empty Container replaces.
        'Scaffold',
        'Placeholder',
        'IconButton',
        'Card',
        'CircleAvatar',
        'AppAvatar',
      }.contains(s.name),
    )
    .toList();

/// Wrappers offered by "Envolver com…" and the slot the wrapped widget goes
/// into.
const wrapperSlots = <String, String>{
  'Form': 'child',
  'Padding': 'child',
  'Center': 'child',
  'Align': 'child',
  'Container': 'child',
  'SizedBox': 'child',
  'Expanded': 'child',
  'Flexible': 'child',
  'GestureDetector': 'child',
  'InkWell': 'child',
  'SingleChildScrollView': 'child',
  'Row': 'children',
  'Column': 'children',
  'Stack': 'children',
  'Card': 'child',
  'Visibility': 'child',
  'AppPressable': 'child',
  'AppTilt': 'child',
};

/// Extra args used when wrapping (so the result compiles).
const wrapperDefaults = <String, String>{
  'Padding': 'padding: const EdgeInsets.all(8)',
  'Align': 'alignment: Alignment.center',
  'GestureDetector': 'onTap: () {}',
  'InkWell': 'onTap: () {}',
  'Visibility': 'visible: true',
  'Form': 'autovalidateMode: AutovalidateMode.disabled',
  'AppPressable': 'onTap: () async {}',
};

/// Single-widget slot names recognised on any widget (including unknown
/// and custom ones) when their value is not a plain string.
const genericSingleSlots = {
  'child',
  'body',
  'appBar',
  'title',
  'leading',
  'trailing',
  'subtitle',
  'floatingActionButton',
  'bottomNavigationBar',
  'bottomSheet',
  'drawer',
  'endDrawer',
  'icon',
  'activeIcon',
  'label',
  'content',
  'flexibleSpace',
  'secondary',
  'avatar',
  'background',
  'prefixIcon',
  'suffixIcon',
  'prefix',
  'suffix',
  'selectedIcon',
  // AnimatedCrossFade's two contents.
  'firstChild',
  'secondChild',
};

const genericMultiSlots = {
  'children',
  'actions',
  'items',
  'destinations',
  'tabs',
  'slivers',
  'persistentFooterButtons',
};

const genericBuilderSlots = {'itemBuilder', 'builder', 'separatorBuilder'};

/// Types that are values, never widgets (helps the parser decide).
const valueTypes = {
  'EdgeInsets',
  'EdgeInsetsDirectional',
  'TextStyle',
  'Color',
  'Colors',
  'BoxDecoration',
  'BorderRadius',
  'Radius',
  'Border',
  'BorderSide',
  'BoxShadow',
  'Offset',
  'LinearGradient',
  'RadialGradient',
  'Alignment',
  'Size',
  'Duration',
  'InputDecoration',
  'ButtonStyle',
  'RoundedRectangleBorder',
  'TextSpan',
  'Theme',
  'MediaQuery',
  'Navigator',
  'ScaffoldMessenger',
  'Uri',
  'DateTime',
  'SingleActivator',
  'LogicalKeyboardKey',
  'Icons',
  'FontWeight',
};

/// What a text field (TextField / TextFormField) offers in the panel.
const _textFieldProps = [
  PropSpec('style', PropType.textStyle, 'Estilo do texto', section: PropSection.text),
  PropSpec(
    'textAlign',
    PropType.enumeration,
    'Alinhamento do texto',
    enumType: 'TextAlign',
    enumValues: ['left', 'center', 'right', 'justify', 'start', 'end'],
    section: PropSection.text,
  ),
  PropSpec('decoration.hintStyle', PropType.textStyle, 'Estilo da dica', section: PropSection.text),
  PropSpec(
    'decoration.labelStyle',
    PropType.textStyle,
    'Estilo do rótulo',
    section: PropSection.text,
  ),
  PropSpec('cursorColor', PropType.color, 'Cor do cursor'),
  PropSpec('decoration.contentPadding', PropType.edgeInsets, 'Espaço interno'),
  PropSpec('decoration.labelText', PropType.text, 'Rótulo', section: PropSection.text),
  PropSpec('decoration.hintText', PropType.text, 'Dica', section: PropSection.text),
  PropSpec('obscureText', PropType.boolean, 'Ocultar texto'),
  PropSpec(
    'keyboardType',
    PropType.enumeration,
    'Teclado',
    enumType: 'TextInputType',
    enumValues: [
      'text',
      'multiline',
      'number',
      'phone',
      'datetime',
      'emailAddress',
      'url',
      'visiblePassword',
      'name',
    ],
  ),
  PropSpec('maxLines', PropType.integer, 'Máx. linhas', section: PropSection.text),
  PropSpec('maxLength', PropType.integer, 'Máx. caracteres', section: PropSection.text),
  PropSpec(
    'textCapitalization',
    PropType.enumeration,
    'Letras maiúsculas',
    enumType: 'TextCapitalization',
    enumValues: ['none', 'sentences', 'words', 'characters'],
  ),
  PropSpec('decoration.prefixText', PropType.text, 'Prefixo', section: PropSection.text),
  PropSpec('decoration.suffixText', PropType.text, 'Sufixo', section: PropSection.text),
  PropSpec('decoration.helperText', PropType.text, 'Texto de ajuda', section: PropSection.text),
  PropSpec('decoration.filled', PropType.boolean, 'Fundo preenchido'),
  PropSpec('decoration.fillColor', PropType.color, 'Cor de fundo'),
  PropSpec('readOnly', PropType.boolean, 'Somente leitura'),
  PropSpec('autofocus', PropType.boolean, 'Foco ao abrir'),
];
