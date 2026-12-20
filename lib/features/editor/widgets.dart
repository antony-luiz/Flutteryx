import 'package:flutter/material.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';

import '../../app/theme.dart';
import '../../app/ui_kit.dart';

import '../../app/i18n.dart';

/// Small shared building blocks for dense editor panels.

class PanelHeader extends StatelessWidget {
  const PanelHeader({super.key, required this.title, this.actions = const [], this.leading});
  final String title;
  final List<Widget> actions;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.14,
                color: c.text,
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// The inspector's categories (DESIGN.md › Side panels), in toolbar order;
/// visibility (conditions, show/hide) lives in Layout.
enum InspectorTab { layout, style, data, actions, advanced }

/// Collapsible section used by the properties panel; [tab] is the inspector
/// category it is shown in.
class Section extends StatefulWidget {
  const Section({
    super.key,
    required this.title,
    required this.children,
    this.initiallyOpen = true,
    this.trailing,
    this.tab = InspectorTab.layout,
  });
  final String title;
  final List<Widget> children;
  final bool initiallyOpen;
  final Widget? trailing;
  final InspectorTab tab;

  @override
  State<Section> createState() => _SectionState();
}

class _SectionState extends State<Section> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: PanelDivider(
            widget.title,
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?widget.trailing,
                Icon(
                  _open ? TablerIcons.chevron_down : TablerIcons.chevron_right,
                  size: 13,
                  color: c.textDim,
                ),
              ],
            ),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: widget.children,
            ),
          ),
      ],
    );
  }
}

/// Label + field row.
class FieldRow extends StatelessWidget {
  const FieldRow({
    super.key,
    required this.label,
    required this.child,
    this.onReset,
    this.labelWidth = 92,
  });
  final String label;
  final Widget child;
  final VoidCallback? onReset;
  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: c.textMuted),
            ),
          ),
          Expanded(child: child),
          SizedBox(
            width: 22,
            child: onReset == null
                ? null
                : InkWell(
                    onTap: onReset,
                    borderRadius: BorderRadius.circular(6),
                    child: Tooltip(
                      message: tr('Remover valor'),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(TablerIcons.x, size: 13, color: c.textMuted),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// A draggable divider that resizes a neighbouring panel.
class ResizeHandle extends StatelessWidget {
  const ResizeHandle({super.key, required this.onDrag, this.vertical = true, this.onEnd});
  final ValueChanged<double> onDrag;
  final VoidCallback? onEnd;

  /// true: a vertical bar resizing widths.
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return MouseRegion(
      cursor: vertical ? SystemMouseCursors.resizeColumn : SystemMouseCursors.resizeRow,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: vertical ? (d) => onDrag(d.delta.dx) : null,
        onVerticalDragUpdate: vertical ? null : (d) => onDrag(d.delta.dy),
        onHorizontalDragEnd: vertical ? (_) => onEnd?.call() : null,
        onVerticalDragEnd: vertical ? null : (_) => onEnd?.call(),
        child: SizedBox(
          width: vertical ? 5 : double.infinity,
          height: vertical ? double.infinity : 5,
          child: Center(
            child: Container(
              width: vertical ? 1 : double.infinity,
              height: vertical ? double.infinity : 1,
              color: c.border,
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact numeric text field committing on change (debounced by caller).
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.value,
    required this.onChanged,
    this.hint,
    this.integer = false,
  });
  final num? value;
  final ValueChanged<num?> onChanged;
  final String? hint;
  final bool integer;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late final _c = TextEditingController(text: _fmt(widget.value));
  final _focus = FocusNode();

  static String _fmt(num? v) {
    if (v == null) return '';
    if (v is double && v.isInfinite) return '∞';
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toString();
  }

  @override
  void didUpdateWidget(covariant NumberField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _fmt(widget.value) != _c.text) _c.text = _fmt(widget.value);
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _emit(String t) {
    final s = t.trim().replaceAll(',', '.');
    if (s.isEmpty) return widget.onChanged(null);
    if (s == '∞' || s.toLowerCase() == 'inf') return widget.onChanged(double.infinity);
    final v = widget.integer ? int.tryParse(s) : double.tryParse(s);
    if (v != null) widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _c,
    focusNode: _focus,
    style: const TextStyle(fontSize: 12),
    decoration: InputDecoration(hintText: widget.hint),
    onChanged: _emit,
  );
}

/// Text field that keeps its own text while focused.
class SyncedTextField extends StatefulWidget {
  const SyncedTextField({
    super.key,
    required this.value,
    required this.onChanged,
    this.hint,
    this.monospace = false,
    this.maxLines = 1,
    this.onSubmitted,
    this.errorText,
  });
  final String value;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? hint;
  final bool monospace;
  final int maxLines;
  final String? errorText;

  @override
  State<SyncedTextField> createState() => _SyncedTextFieldState();
}

class _SyncedTextFieldState extends State<SyncedTextField> {
  late final _c = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void didUpdateWidget(covariant SyncedTextField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && widget.value != _c.text) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _c,
    focusNode: _focus,
    maxLines: widget.maxLines,
    minLines: 1,
    style: TextStyle(fontSize: 12, fontFamily: widget.monospace ? loomMono : null),
    decoration: InputDecoration(hintText: widget.hint, errorText: widget.errorText),
    onChanged: widget.onChanged,
    onSubmitted: widget.onSubmitted,
  );
}

/// Icon button with tooltip that shows the shortcut.
class ToolButton extends StatelessWidget {
  const ToolButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.color,
    this.active = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final bool active;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: IconButton(
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 16,
        color: onPressed == null ? null : (active ? LoomColors.of(context).textStrong : color),
      ),
      style: IconButton.styleFrom(backgroundColor: active ? LoomColors.of(context).segment : null),
    ),
  );
}

/// Compact search box used above lists.
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.hint,
    required this.onChanged,
    this.shortcut,
    this.focusNode,
    this.controller,
  });
  final String hint;
  final ValueChanged<String> onChanged;

  /// To focus it from a shortcut (Ctrl+K) and clear it.
  final FocusNode? focusNode;
  final TextEditingController? controller;

  /// Shortcut shown at the right (`Ctrl+K`).
  final String? shortcut;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 32,
    child: TextField(
      focusNode: focusNode,
      controller: controller,
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        prefixIcon: const Icon(TablerIcons.search, size: 14),
        prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 30),
        suffixIcon: shortcut == null
            ? null
            : Padding(padding: const EdgeInsets.all(7), child: KbdHint(shortcut!)),
        suffixIconConstraints: const BoxConstraints(minHeight: 30),
      ),
      style: const TextStyle(fontSize: 12.5),
      onChanged: onChanged,
    ),
  );
}
