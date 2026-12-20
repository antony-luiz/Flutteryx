import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/i18n.dart';
import '../../app/strings.dart';
import '../../app/theme.dart';
import '../../app/ui_kit.dart';

/// One choice of a [showSearchPicker] dialog.
class PickItem<T> {
  const PickItem(
    this.value,
    this.label, {
    this.icon,
    this.iconColor,
    this.trailing,
    this.unavailable,
    this.keywords = '',
  });
  final T value;
  final String label;
  final IconData? icon;
  final Color? iconColor;

  /// Mono text on the right (a type: `String`, `List<X>?`).
  final String? trailing;

  /// Why it can't be picked (shown dimmed), or null.
  final String? unavailable;

  /// Extra words the search matches.
  final String keywords;
}

/// A titled group of [PickItem]s.
typedef PickSection<T> = (String title, List<PickItem<T>> items);

/// Centered dialog with a search box over grouped choices (values of the
/// action editor, actions to insert). Returns the picked value, or null.
Future<T?> showSearchPicker<T>(
  BuildContext context, {
  required String title,
  required List<PickSection<T>> sections,
  String? hint,
}) => showDialog<T>(
  context: context,
  builder: (_) => _SearchPicker<T>(title: title, sections: sections, hint: hint),
);

class _SearchPicker<T> extends StatefulWidget {
  const _SearchPicker({required this.title, required this.sections, this.hint});
  final String title;
  final List<PickSection<T>> sections;
  final String? hint;

  @override
  State<_SearchPicker<T>> createState() => _SearchPickerState<T>();
}

class _SearchPickerState<T> extends State<_SearchPicker<T>> {
  String _query = '';

  static String _fold(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[áàâã]'), 'a')
      .replaceAll(RegExp('[éê]'), 'e')
      .replaceAll('í', 'i')
      .replaceAll(RegExp('[óôõ]'), 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ç', 'c');

  List<PickSection<T>> get _visible {
    final q = _fold(_query.trim());
    if (q.isEmpty) return widget.sections;
    return [
      for (final (title, items) in widget.sections)
        if (items.where((i) => _matches(i, title, q)).toList() case final hit when hit.isNotEmpty)
          (title, hit),
    ];
  }

  bool _matches(PickItem<T> i, String section, String q) =>
      _fold('${i.label} ${i.trailing ?? ''} ${i.keywords} $section').contains(q);

  void _pickFirst() {
    for (final (_, items) in _visible) {
      for (final i in items) {
        if (i.unavailable == null) return Navigator.pop(context, i.value);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final visible = _visible;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CallbackShortcuts(
              bindings: {const SingleActivator(LogicalKeyboardKey.enter): _pickFirst},
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(TablerIcons.search, size: 18),
                  hintText: widget.hint ?? tr('Pesquisar'),
                ),
                onChanged: (t) => setState(() => _query = t),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(tr('Nada encontrado.'), style: TextStyle(color: c.textMuted)),
                    )
                  : ListView(
                      children: [
                        for (final (title, items) in visible) ...[
                          if (title.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                              child: SectionLabel(title),
                            ),
                          for (final i in items) _tile(context, c, i),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: Text(S.cancel))],
    );
  }

  Widget _tile(BuildContext context, LoomColors c, PickItem<T> i) {
    final off = i.unavailable != null;
    return ListTile(
      dense: true,
      enabled: !off,
      minLeadingWidth: 16,
      leading: i.icon == null
          ? null
          : Icon(i.icon, size: 16, color: off ? c.textDim : i.iconColor ?? c.accent),
      title: Text(i.label, overflow: TextOverflow.ellipsis),
      subtitle: off ? Text(i.unavailable!, style: TextStyle(fontSize: 11, color: c.textDim)) : null,
      trailing: i.trailing == null || i.trailing!.isEmpty
          ? null
          : Text(i.trailing!, style: monoStyle(color: c.textMuted)),
      onTap: off ? null : () => Navigator.pop(context, i.value),
    );
  }
}
