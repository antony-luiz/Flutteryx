import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../core/codec/font_awesome_icons.dart';
import '../../core/codec/material_icons.dart';
import '../../core/codec/material_icons_all.dart';
import '../../core/theme/icon_packs.dart';

import '../../app/i18n.dart';

/// Name of an icon value (`home` / `bolt`), for labels.
String? iconName(Object? v) {
  if (v is PackGlyph) return projectIconName(v);
  if (v is FaIconData) {
    for (final e in allFontAwesomeIcons.entries) {
      if (e.value == v) return e.key;
    }
  } else if (v is IconData) {
    for (final e in allMaterialIcons.entries) {
      if (e.value == v) return e.key;
    }
  }
  return null;
}

/// Widget showing either kind of icon value.
Widget iconPreview(Object? v, {double size = 18, Color? color}) {
  if (v is PackGlyph) return PackIcon(v, size: size, color: color);
  if (v is FaIconData) return FaIcon(v, size: size, color: color);
  return Icon(v is IconData ? v : Icons.help_outline, size: size, color: color);
}

/// Icon list with Material, Font Awesome and one tab per project icon
/// pack ([packs], Tema › Ícones). Returns Dart code: `Icons.home`,
/// `FontAwesomeIcons.bolt` or `TablerIcons.home`.
Future<String?> pickIcon(
  BuildContext context, {
  bool fontAwesome = true,
  bool startOnFontAwesome = false,
  List<IconPack> packs = const [],
  String? startOnClass,
}) => showDialog<String>(
  context: context,
  builder: (_) => _IconPicker(
    fontAwesome: fontAwesome,
    startOnFa: startOnFontAwesome,
    packs: packs,
    startOnClass: startOnClass,
  ),
);

/// The pack whose class starts [code] (`TablerIcons.home` → TablerIcons).
String? iconClassOf(String? code) {
  final first = code?.split('.').first;
  return first != null && projectIconClasses.containsKey(first) ? first : null;
}

class _IconPicker extends StatefulWidget {
  const _IconPicker({
    required this.fontAwesome,
    required this.startOnFa,
    required this.packs,
    this.startOnClass,
  });
  final bool fontAwesome;
  final bool startOnFa;
  final List<IconPack> packs;
  final String? startOnClass;

  @override
  State<_IconPicker> createState() => _IconPickerState();
}

class _IconPickerState extends State<_IconPicker> {
  String _q = '';

  /// 'material', 'fa' or a pack id.
  late String _tab = _startTab();

  /// Class shown for a pack with several (Phosphor's styles).
  final _classOf = <String, String>{};

  String _startTab() {
    for (final pk in widget.packs) {
      final c = pk.classes.where((c) => c.name == widget.startOnClass).firstOrNull;
      if (c != null) {
        _classOf[pk.id] = c.name;
        return pk.id;
      }
    }
    return widget.fontAwesome && widget.startOnFa ? 'fa' : 'material';
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final q = _q.toLowerCase();
    final pack = widget.packs.where((x) => x.id == _tab).firstOrNull;
    final cls = pack?.classes.firstWhere(
      (k) => k.name == _classOf[pack.id],
      orElse: () => pack.classes.first,
    );
    final fa = _tab == 'fa';
    final names = cls != null
        ? cls.icons.keys.where((k) => q.isEmpty || k.toLowerCase().contains(q)).toList()
        : fa
        ? allFontAwesomeIcons.keys.where((k) => q.isEmpty || k.toLowerCase().contains(q)).toList()
        : (q.isEmpty ? materialIcons.keys : allMaterialIcons.keys.where((k) => k.contains(q)))
              .toList();
    String codeOf(String n) => cls != null
        ? '${cls.name}.$n'
        : fa
        ? 'FontAwesomeIcons.$n'
        : 'Icons.$n';
    Object? valueOf(String n) => cls != null
        ? cls.icons[n]
        : fa
        ? allFontAwesomeIcons[n]
        : allMaterialIcons[n];
    return AlertDialog(
      title: Row(
        children: [
          Text(S.pickIcon),
          const SizedBox(width: 16),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: 'material', label: Text(tr('Material'))),
                    // Only when the project has font_awesome_flutter.
                    if (widget.fontAwesome)
                      ButtonSegment(value: 'fa', label: Text(tr('Font Awesome'))),
                    for (final pk in widget.packs) ButtonSegment(value: pk.id, label: Text(pk.id)),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 640,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: S.searchIcons,
                      prefixIcon: const Icon(TablerIcons.search, size: 16),
                      suffixText: trf('{0} ícones', [names.length]),
                    ),
                    onChanged: (v) => setState(() => _q = v),
                  ),
                ),
                if (pack != null && pack.classes.length > 1) ...[
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: cls!.name,
                    style: monoStyle(size: 12, color: c.text),
                    items: [
                      for (final k in pack.classes)
                        DropdownMenuItem(value: k.name, child: Text(k.name)),
                    ],
                    onChanged: (v) => setState(() => _classOf[pack.id] = v!),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 76,
                  childAspectRatio: 0.95,
                ),
                itemCount: names.length,
                itemBuilder: (_, i) {
                  final n = names[i];
                  return Tooltip(
                    message: n,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => Navigator.pop(context, codeOf(n)),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          iconPreview(valueOf(n), size: 22),
                          const SizedBox(height: 6),
                          Text(
                            n,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 9.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel))],
    );
  }
}
