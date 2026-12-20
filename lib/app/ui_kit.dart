import 'package:flutter/material.dart';

import 'theme.dart';

/// Building blocks of the Flutteryx design system (DESIGN.md). Use these
/// instead of ad-hoc colors so every screen looks the same.

/// Pill group with one active segment (devices, panel tabs, filters).
class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.height = 26,
    this.expand = false,
    this.padding = 10,
  });

  /// value → label (or a widget via [Segment]).
  final List<Segment<T>> items;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  /// Horizontal padding inside each segment.
  final double padding;

  /// Segments share the width equally.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    Widget seg(Segment<T> s) {
      final active = s.value == value;
      final child = Tooltip(
        message: s.tooltip ?? '',
        child: InkWell(
          onTap: () => onChanged(s.value),
          borderRadius: BorderRadius.circular(6),
          child: AnimatedContainer(
            duration: LoomMotion.fast,
            curve: LoomMotion.curve,
            height: height,
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: padding),
            decoration: BoxDecoration(
              color: active ? c.segment : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                fontSize: 12,
                color: active ? LoomColors.of(context).textStrong : c.textMuted,
                fontWeight: active ? FontWeight.w500 : FontWeight.w400,
              ),
              child: IconTheme.merge(
                data: IconThemeData(
                  size: 15,
                  color: active ? LoomColors.of(context).textStrong : c.textMuted,
                ),
                child: s.child,
              ),
            ),
          ),
        ),
      );
      return expand ? Expanded(child: child) : child;
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [for (final s in items) seg(s)],
      ),
    );
  }
}

/// The tab switch animation (DESIGN.md › Motion): when [tabKey] changes the
/// content fades in while rising 4px, in [LoomMotion.tab]. The child is kept
/// (no second copy, state stays), so it is cheap; wrap the content of every
/// tab, side panel view, inspector category, section or workspace with it.
class TabFade extends StatefulWidget {
  const TabFade({super.key, required this.tabKey, required this.child});

  /// What is open (the tab, view or section); a new value plays the fade.
  final Object? tabKey;
  final Widget child;

  @override
  State<TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<TabFade> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: LoomMotion.tab, value: 1);
  late final _t = CurvedAnimation(parent: _c, curve: LoomMotion.curve);

  @override
  void didUpdateWidget(TabFade old) {
    super.didUpdateWidget(old);
    if (old.tabKey != widget.tabKey) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _t.dispose();
    _c.dispose();
    super.dispose();
  }

  // Same widget shape at rest and while animating, so the child is never
  // rebuilt from scratch; at rest opacity 1 and offset 0 cost nothing.
  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _t,
    child: AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (_, child) =>
          Transform.translate(offset: Offset(0, 4 * (1 - _t.value)), child: child),
    ),
  );
}

/// The balloon animation (DESIGN.md › Motion) for `showGeneralDialog` and
/// custom popovers: a fade with [LoomMotion.curve], the same as the dialogs
/// and tooltips of the theme. Use with `transitionDuration: LoomMotion.popup`.
Widget loomPopupTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) => FadeTransition(
  opacity: CurvedAnimation(parent: animation, curve: LoomMotion.curve),
  child: child,
);

class Segment<T> {
  const Segment(this.value, this.child, {this.tooltip});
  final T value;
  final Widget child;
  final String? tooltip;
}

/// Icon segments for a side panel's views (DESIGN.md › Side panels): every
/// segment is an icon with its name as tooltip; only the active one also
/// shows the name.
List<Segment<T>> iconSegments<T>(T value, List<(T, IconData, String)> items) => [
  for (final (v, icon, label) in items)
    Segment(
      v,
      v == value
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [Icon(icon), const SizedBox(width: 5), Text(label)],
            )
          : Icon(icon),
      tooltip: label,
    ),
];

/// The one-line toolbar on top of a side panel (DESIGN.md › Side panels): no
/// title, the view segments on the left and up to three icon buttons on the
/// right ([PanelIconButton], the last one the filled `+` when it creates).
class PanelToolbar extends StatelessWidget {
  const PanelToolbar({super.key, required this.leading, this.actions = const []});
  final Widget leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: leading),
            ),
          ),
          for (final a in actions) ...[const SizedBox(width: 4), a],
        ],
      ),
    );
  }
}

/// 24×24 icon button of a [PanelToolbar]. [filled] is the panel's main
/// action (the `+`); [active] marks a toggle that is on (search open).
class PanelIconButton extends StatelessWidget {
  const PanelIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.filled = false,
    this.active = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool filled;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(6),
        child: PanelIconBox(icon: icon, filled: filled, active: active, enabled: onPressed != null),
      ),
    );
  }
}

/// The look of a [PanelIconButton], for buttons that are menus.
class PanelIconBox extends StatelessWidget {
  const PanelIconBox({
    super.key,
    required this.icon,
    this.filled = false,
    this.active = false,
    this.enabled = true,
  });
  final IconData icon;
  final bool filled;
  final bool active;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: filled
            ? c.text
            : active
            ? c.segment
            : null,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(
        icon,
        size: 15,
        color: filled
            ? c.bg
            : !enabled
            ? c.textDim
            : active
            ? c.textStrong
            : c.textSecondary,
      ),
    );
  }
}

/// Thin divider with a label (DESIGN.md › Side panels): what the panel shows
/// under its toolbar, and the groups inside a view. [detail] goes in mono.
class PanelDivider extends StatelessWidget {
  const PanelDivider(
    this.label, {
    super.key,
    this.detail,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(12, 10, 12, 4),
  });
  final String label;
  final String? detail;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    // The text keeps its width (up to 80%); the line takes the rest.
    return Padding(
      padding: padding,
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.8),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: label),
                    if (detail != null && detail!.isNotEmpty)
                      TextSpan(
                        text: '  $detail',
                        style: monoStyle(size: 11, color: c.textDim),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: c.textMuted),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Container(height: 1, color: c.border)),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      ),
    );
  }
}

/// Bordered group of controls (zoom −/+ next to the device segments).
class ControlGroup extends StatelessWidget {
  const ControlGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// 1px vertical divider inside toolbars.
class VDivider extends StatelessWidget {
  const VDivider({super.key, this.height = 16, this.margin = 8});
  final double height;
  final double margin;

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: height,
    margin: EdgeInsets.symmetric(horizontal: margin),
    color: LoomColors.of(context).borderStrong,
  );
}

/// Keyboard shortcut hint (`⌘K`, `Ctrl+K`).
class KbdHint extends StatelessWidget {
  const KbdHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: c.borderStrong),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: monoStyle(size: 10.5, color: c.textDim)),
    );
  }
}

/// Tertiary "+ Adicionar …" action (DESIGN.md › Buttons): plain secondary
/// text with the rounded hover fill of a [TextButton]. Disabled (null
/// [onPressed]) it is greyed out.
class AddLink extends StatelessWidget {
  const AddLink(this.label, {super.key, this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(onPressed: onPressed, child: Text('+ $label')),
  );
}

/// [AddLink] that opens a menu: same look and hover, rounded.
class AddMenuLink<T> extends StatelessWidget {
  const AddMenuLink(
    this.label, {
    super.key,
    required this.itemBuilder,
    required this.onSelected,
    this.tooltip,
  });
  final String label;
  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T> onSelected;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: Material(
        type: MaterialType.transparency,
        child: PopupMenuButton<T>(
          popUpAnimationStyle: LoomMotion.popupStyle,
          tooltip: tooltip ?? label,
          itemBuilder: itemBuilder,
          onSelected: onSelected,
          child: Container(
            constraints: const BoxConstraints(minHeight: 30),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.centerLeft,
            child: Text(
              '+ $label',
              style: TextStyle(fontSize: 12.5, color: LoomColors.of(context).textSecondary),
            ),
          ),
        ),
      ),
    ),
  );
}

/// UPPERCASE section label, optionally with a count and trailing widget.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.count, this.trailing, this.onTap});
  final String text;
  final int? count;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final row = Row(
      children: [
        Expanded(child: Text(text.toUpperCase(), style: sectionHeaderStyle(c))),
        if (count != null) Text('$count', style: monoStyle(size: 11, color: c.textMuted)),
        if (trailing != null) ...[const SizedBox(width: 6), trailing!],
      ],
    );
    return onTap == null
        ? row
        : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(6), child: row);
  }
}

/// Small status dot (green = saved/ok, amber = pending, red = error).
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, this.color = Loom.success, this.size = 6});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// List marker: circle for pages, square for components; accent when active.
class ListDot extends StatelessWidget {
  const ListDot({super.key, required this.active, this.square = false});
  final bool active;
  final bool square;

  @override
  Widget build(BuildContext context) => Container(
    width: 6,
    height: 6,
    decoration: BoxDecoration(
      color: active
          ? LoomColors.of(context).accent
          : (square ? LoomColors.of(context).dotComponent : LoomColors.of(context).dotPage),
      borderRadius: BorderRadius.circular(square ? 1 : 3),
    ),
  );
}

/// Card used in inspectors ("Ao clicar · Fechar teclado").
class LoomCard extends StatelessWidget {
  const LoomCard({super.key, required this.child, this.onTap, this.padding});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final box = Container(
      padding: padding ?? const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: LoomColors.of(context).cardBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
    return onTap == null
        ? box
        : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8), child: box);
  }
}

/// Paints the canvas dot grid (`radial-gradient(#17191c 1px …) 18px`).
class DotGridPainter extends CustomPainter {
  const DotGridPainter(this.color, {this.spacing = 18});
  final Color color;
  final double spacing;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var y = spacing / 2; y < size.height; y += spacing) {
      for (var x = spacing / 2; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(DotGridPainter old) => old.color != color || old.spacing != spacing;
}

/// Item of a side menu of categories (Configurações, Configurações do
/// app): icon and label, highlighted when [active].
class SideNavItem extends StatelessWidget {
  const SideNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.glyph,
    this.trailing,
    this.monoLabel = false,
  });
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  /// A count or short detail on the right, in mono ("5", "3 campos").
  final String? trailing;

  /// Label in mono (class and type names).
  final bool monoLabel;

  /// Drawn instead of [icon], in the item's color (e.g. [FlutterGlyph]).
  final Widget Function(Color color)? glyph;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    final iconColor = active ? c.textStrong : c.textMuted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: active ? c.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(7),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                glyph?.call(iconColor) ?? Icon(icon, size: 16, color: iconColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: monoLabel
                        ? monoStyle(size: 12.5, color: active ? c.textStrong : c.text2)
                        : TextStyle(fontSize: 13, color: active ? c.textStrong : c.text2),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  Text(trailing!, style: monoStyle(size: 11, color: c.textMuted)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A page made of sections chosen in a side menu (Configurações,
/// Configurações do app, Dados, Versões): the 230px menu on the left with the
/// page title, an optional help line and [nav]; the section on the right.
/// See DESIGN.md › Pages with sections.
class SideNavLayout extends StatelessWidget {
  const SideNavLayout({
    super.key,
    required this.title,
    this.subtitle,
    required this.nav,
    required this.child,
    this.sectionKey,
  });
  final String title;
  final String? subtitle;

  /// The open section: changing it plays the tab switch ([TabFade]).
  final Object? sectionKey;

  /// [SideNavSection]s, [SideNavItem]s and [SideNavAdd]s.
  final List<Widget> nav;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Container(
      color: c.bg,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 230,
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(right: BorderSide(color: c.border)),
            ),
            padding: const EdgeInsets.fromLTRB(10, 18, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(8, 0, 8, subtitle == null ? 14 : 4),
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: c.textStrong,
                    ),
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 14),
                    child: Text(subtitle!, style: TextStyle(fontSize: 11.5, color: c.textMuted)),
                  ),
                // The menu scrolls when the window is short.
                Expanded(child: ListView(children: nav)),
              ],
            ),
          ),
          Expanded(
            child: TabFade(tabKey: sectionKey, child: child),
          ),
        ],
      ),
    );
  }
}

/// Group header of a [SideNavLayout] menu (UPPERCASE 11px).
class SideNavSection extends StatelessWidget {
  const SideNavSection(this.label, {super.key, this.first = false});
  final String label;

  /// The first group: no space above.
  final bool first;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: EdgeInsets.fromLTRB(10, first ? 0 : 12, 10, 4), child: SectionLabel(label));
}

/// "+ Adicionar …" at the end of a group of a [SideNavLayout] menu.
class SideNavAdd extends StatelessWidget {
  const SideNavAdd(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(onPressed: onTap, child: Text(label)),
  );
}

/// Top of a section page: icon, title (headlineSmall 600), [actions] on the
/// same line, and a help line below. Same in every page with sections.
class SectionPageHeader extends StatelessWidget {
  const SectionPageHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actions = const [],
    this.glyph,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> actions;

  /// Drawn instead of [icon] (e.g. [FlutterGlyph]).
  final Widget? glyph;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              glyph ?? Icon(icon, size: 22, color: c.textSecondary),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(width: 14),
                Expanded(child: Wrap(spacing: 8, runSpacing: 6, children: actions)),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(color: c.textMuted)),
        ],
      ),
    );
  }
}

/// The Flutter logo in one color, to sit among the neutral icons.
class FlutterGlyph extends StatelessWidget {
  const FlutterGlyph({super.key, this.size = 16, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _FlutterGlyphPainter(color));
}

class _FlutterGlyphPainter extends CustomPainter {
  const _FlutterGlyphPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final path = Path()
      ..addPolygon(const [
        Offset(14.314, 0),
        Offset(2.3, 12),
        Offset(6, 15.7),
        Offset(21.684, 0.013),
        Offset(14.327, 0.013),
      ], true)
      ..addPolygon(const [
        Offset(14.328, 11.072),
        Offset(7.857, 17.53),
        Offset(14.327, 24),
        Offset(21.7, 24),
        Offset(15.24, 17.532),
        Offset(21.7, 11.072),
      ], true);
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_FlutterGlyphPainter old) => old.color != color;
}

/// A progress bar with what is happening, [trailing] (e.g. the percentage)
/// and a [detail] line. A null [value] means the amount is unknown.
class LoomProgress extends StatelessWidget {
  const LoomProgress({super.key, required this.title, this.value, this.trailing, this.detail});
  final String title;
  final double? value;
  final String? trailing;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final c = LoomColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: c.text),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 10),
              Text(trailing!, style: monoStyle(size: 12, color: c.textStrong)),
            ],
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 6,
            color: c.accent,
            backgroundColor: c.border,
          ),
        ),
        if (detail != null) ...[
          const SizedBox(height: 6),
          Text(
            detail!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: c.textMuted),
          ),
        ],
      ],
    );
  }
}

/// Disposes [notifiers] (text controllers made for a dialog) when the dialog
/// leaves the tree, after its closing animation. Wrap the dialog with it.
class DisposeWith extends StatefulWidget {
  const DisposeWith({super.key, required this.notifiers, required this.child});
  final List<ChangeNotifier> notifiers;
  final Widget child;

  @override
  State<DisposeWith> createState() => _DisposeWithState();
}

class _DisposeWithState extends State<DisposeWith> {
  @override
  void dispose() {
    for (final n in widget.notifiers) {
      n.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The on/off switch of the editor, always in the same compact size
/// (DESIGN.md › Switches). Use it instead of a bare `Switch`.
class LoomSwitch extends StatelessWidget {
  const LoomSwitch({super.key, required this.value, required this.onChanged});

  final bool value;

  /// Null: disabled.
  final ValueChanged<bool>? onChanged;

  /// Size of every switch in the editor.
  static const width = 42.0;
  static const height = 26.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: FittedBox(
      fit: BoxFit.contain,
      child: Switch(
        value: value,
        onChanged: onChanged,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
  );
}

/// A row with a title (and help) and a [LoomSwitch] at the end; clicking the
/// row toggles it. Use it instead of `SwitchListTile`.
class LoomSwitchTile extends StatelessWidget {
  const LoomSwitchTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.dense,
    this.contentPadding,
  });

  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool? dense;
  final EdgeInsetsGeometry? contentPadding;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: dense,
    contentPadding: contentPadding,
    enabled: onChanged != null,
    title: title,
    subtitle: subtitle,
    trailing: LoomSwitch(value: value, onChanged: onChanged),
    onTap: onChanged == null ? null : () => onChanged!(!value),
  );
}
