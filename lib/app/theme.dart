import 'package:flutter/material.dart';

/// Design tokens (see DESIGN.md). Neutral greys, one cyan accent, green only
/// for status, primary buttons in the text color. Dark is `oklch(0.78 0.11
/// 210)` accent on near-black; light is `oklch(0.6 0.13 220)` on white.
///
/// Widgets read colors through [LoomColors.of] so both themes work; the
/// constants below are the dark values (and theme-independent ones).
abstract final class Loom {
  /// The only accent (dark theme): selection, focus, active rail item.
  static const accent = Color(0xFF51CADE);
  static const cyan = accent;

  /// Accent of the light theme.
  static const accentLight = Color(0xFF0091B5);

  /// Legacy brand names mapped to the neutral system.
  static const blue = Color(0xFF1F8FA6);

  /// Inactive rail icons (both themes).
  static const violet = Color(0xFF6B7079);
  static const pink = Color(0xFF9A9FA8);

  static const bg = Color(0xFF0C0D0F);
  static const surface = Color(0xFF0C0D0F);
  static const surface2 = Color(0xFF111215);
  static const hover = Color(0xFF16181B);
  static const selected = Color(0xFF17191D);
  static const segment = Color(0xFF1F2125);
  static const border = Color(0xFF1B1D21);
  static const borderStrong = Color(0xFF24262B);
  static const canvas = Color(0xFF0A0B0C);
  static const canvasDot = Color(0xFF17191C);
  static const text = Color(0xFFE7E8EA);
  static const textStrong = Color(0xFFF3F4F5);
  static const textSecondary = Color(0xFF9A9FA8);
  static const textMuted = Color(0xFF7A7F88);
  static const textDim = Color(0xFF5C6068);

  static const error = Color(0xFFE5675F);
  static const warning = Color(0xFFE3B341);
  static const success = Color(0xFF61D19A);

  // Light theme (Menu DeviceDoc, light variant)
  static const lBg = Color(0xFFFFFFFF);
  static const lSurface = Color(0xFFFFFFFF);
  static const lSurface2 = Color(0xFFF7F7F8);
  static const lHover = Color(0xFFF4F4F5);
  static const lSelected = Color(0xFFF0F0F2);
  static const lSegment = Color(0xFFE6E7EA);
  static const lBorder = Color(0xFFECECEE);
  static const lBorderStrong = Color(0xFFE1E2E5);
  static const lCanvas = Color(0xFFF3F3F5);
  static const lCanvasDot = Color(0xFFDCDDE0);
  static const lText = Color(0xFF17181B);
  static const lTextStrong = Color(0xFF111214);
  static const lTextSecondary = Color(0xFF5F636B);
  static const lTextMuted = Color(0xFF6B6F77);
  static const lTextDim = Color(0xFF9A9DA4);
}

/// Theme-dependent colors; always read them through [LoomColors.of].
@immutable
class LoomColors extends ThemeExtension<LoomColors> {
  const LoomColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.text,
    required this.textMuted,
    required this.hover,
    required this.selected,
    required this.segment,
    required this.borderStrong,
    required this.textSecondary,
    required this.textDim,
    required this.canvas,
    required this.canvasDot,
    required this.textStrong,
    required this.text2,
    required this.item,
    required this.accent,
    required this.onAccent,
    required this.dotPage,
    required this.dotComponent,
    required this.cardBorder,
    required this.code,
  });

  /// Window and panels.
  final Color bg;
  final Color surface;

  /// Inputs, cards, segmented controls.
  final Color surface2;

  /// Panel separators.
  final Color border;
  final Color text;

  /// Section headers, secondary labels.
  final Color textMuted;
  final Color hover;

  /// Selected list item / rail item.
  final Color selected;

  /// Active segment of a segmented control.
  final Color segment;

  /// Buttons and popups outline.
  final Color borderStrong;
  final Color textSecondary;

  /// Paths, hints, shortcuts.
  final Color textDim;
  final Color canvas;
  final Color canvasDot;

  /// Selected item text.
  final Color textStrong;

  /// Toolbar button text, zoom value.
  final Color text2;

  /// List item text (not selected).
  final Color item;
  final Color accent;

  /// Text drawn on the accent (canvas selection label).
  final Color onAccent;
  final Color dotPage;
  final Color dotComponent;

  /// Border of inspector cards.
  final Color cardBorder;

  /// Code editor background.
  final Color code;

  static LoomColors of(BuildContext context) => Theme.of(context).extension<LoomColors>()!;

  @override
  LoomColors copyWith() => this;

  @override
  LoomColors lerp(LoomColors? other, double t) => t < 0.5 ? this : (other ?? this);
}

/// The one set of animations of the editor (DESIGN.md › Motion). Every
/// animated thing uses one of these; no loose durations or curves.
abstract final class LoomMotion {
  /// Hover, press and the active segment of a [Segmented] changing color.
  static const fast = Duration(milliseconds: 120);

  /// Switching a tab, a side panel view, an inspector category, a section of
  /// a page with sections or a workspace: the new content fades in while
  /// rising 4px ([TabFade] in ui_kit).
  static const tab = Duration(milliseconds: 160);

  /// Balloons (menus, dialogs, popovers, the command palette) opening.
  static const popup = Duration(milliseconds: 150);

  /// Balloons closing (quicker than opening).
  static const popupOut = Duration(milliseconds: 100);

  /// The only curve.
  static const curve = Curves.easeOutCubic;

  /// How long the mouse rests before a tooltip shows (set in the theme; don't
  /// pass `waitDuration` to a [Tooltip]).
  static const tooltipWait = Duration(milliseconds: 500);

  /// Pass to `PopupMenuButton.popUpAnimationStyle` / `showMenu`.
  static const popupStyle = AnimationStyle(
    duration: popup,
    reverseDuration: popupOut,
    curve: curve,
  );
}

const loomFont = 'Segoe UI';

/// Monospace for code, paths and numbers (Geist Mono in the mock-up).
const loomMono = 'Cascadia Mono';
const loomMonoFallback = ['Consolas', 'monospace'];

/// Section header style: 11px, uppercase, spaced (pass the text uppercased).
TextStyle sectionHeaderStyle(LoomColors c) =>
    TextStyle(fontSize: 11, fontWeight: FontWeight.w500, letterSpacing: 0.44, color: c.textMuted);

/// Monospace text style.
TextStyle monoStyle({double size = 11, Color? color}) => TextStyle(
  fontFamily: loomMono,
  fontFamilyFallback: loomMonoFallback,
  fontSize: size,
  color: color,
);

const darkColors = LoomColors(
  bg: Loom.bg,
  surface: Loom.surface,
  surface2: Loom.surface2,
  border: Loom.border,
  text: Loom.text,
  textMuted: Loom.textMuted,
  hover: Loom.hover,
  selected: Loom.selected,
  segment: Loom.segment,
  borderStrong: Loom.borderStrong,
  textSecondary: Loom.textSecondary,
  textDim: Loom.textDim,
  canvas: Loom.canvas,
  canvasDot: Loom.canvasDot,
  textStrong: Loom.textStrong,
  text2: Color(0xFFC9CCD1),
  item: Color(0xFFB4B8BF),
  accent: Loom.accent,
  onAccent: Loom.canvas,
  dotPage: Color(0xFF4A4E56),
  dotComponent: Color(0xFF3A3D44),
  cardBorder: Color(0xFF1F2125),
  code: Color(0xFF0E0F12),
);

const lightColors = LoomColors(
  bg: Loom.lBg,
  surface: Loom.lSurface,
  surface2: Loom.lSurface2,
  border: Loom.lBorder,
  text: Loom.lText,
  textMuted: Loom.lTextMuted,
  hover: Loom.lHover,
  selected: Loom.lSelected,
  segment: Loom.lSegment,
  borderStrong: Loom.lBorderStrong,
  textSecondary: Loom.lTextSecondary,
  textDim: Loom.lTextDim,
  canvas: Loom.lCanvas,
  canvasDot: Loom.lCanvasDot,
  textStrong: Loom.lTextStrong,
  text2: Color(0xFF3A3D43),
  item: Color(0xFF4A4D54),
  accent: Loom.accentLight,
  onAccent: Colors.white,
  dotPage: Color(0xFFA9ACB2),
  dotComponent: Color(0xFFC4C6CB),
  cardBorder: Loom.lSegment,
  code: Color(0xFFFAFAFB),
);

ThemeData buildLoomTheme({bool dark = true}) {
  final c = dark ? darkColors : lightColors;
  final scheme = ColorScheme(
    brightness: dark ? Brightness.dark : Brightness.light,
    // Primary actions use the text color ("Executar"), not the accent.
    primary: c.text,
    onPrimary: c.bg,
    secondary: c.accent,
    onSecondary: c.onAccent,
    tertiary: c.accent,
    onTertiary: c.onAccent,
    error: Loom.error,
    onError: Colors.white,
    surface: c.surface,
    onSurface: c.text,
    surfaceContainerLowest: c.bg,
    surfaceContainerLow: c.surface,
    surfaceContainer: c.surface2,
    surfaceContainerHigh: c.surface2,
    surfaceContainerHighest: c.segment,
    onSurfaceVariant: c.textMuted,
    outline: c.borderStrong,
    outlineVariant: c.border,
  );
  const fontSize = 12.5;
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: scheme.brightness,
    visualDensity: VisualDensity.compact,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    fontFamily: loomFont,
  );
  final textTheme = base.textTheme
      .apply(bodyColor: c.text, displayColor: c.text)
      .copyWith(
        bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: fontSize, color: c.text),
        bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 11.5, color: c.textMuted),
        labelMedium: base.textTheme.labelMedium?.copyWith(fontSize: 12, color: c.text),
        labelSmall: base.textTheme.labelSmall?.copyWith(fontSize: 11, color: c.textMuted),
        titleSmall: base.textTheme.titleSmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
        // Page titles: 600 weight, slightly tight (design: letter-spacing -0.01em).
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.22,
          color: c.text,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.14,
        ),
      );
  OutlineInputBorder border(Color col) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: col),
  );
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(7));
  return base.copyWith(
    scaffoldBackgroundColor: c.bg,
    canvasColor: c.surface,
    dividerColor: c.border,
    textTheme: textTheme,
    extensions: [c],
    hoverColor: c.hover,
    splashFactory: NoSplash.splashFactory,
    highlightColor: c.hover,
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    iconTheme: IconThemeData(size: 16, color: c.textSecondary),
    tooltipTheme: TooltipThemeData(
      waitDuration: LoomMotion.tooltipWait,
      textStyle: TextStyle(fontFamily: loomFont, fontSize: 11.5, color: c.text),
      decoration: BoxDecoration(
        color: c.surface2,
        border: Border.all(color: c.borderStrong),
        borderRadius: BorderRadius.circular(6),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: c.surface2,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      hintStyle: TextStyle(fontFamily: loomFont, fontSize: fontSize, color: c.textDim),
      labelStyle: TextStyle(fontFamily: loomFont, fontSize: fontSize, color: c.textMuted),
      prefixIconColor: c.textDim,
      suffixIconColor: c.textDim,
      border: border(c.border),
      enabledBorder: border(c.border),
      focusedBorder: border(c.accent),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surface2),
        side: WidgetStatePropertyAll(BorderSide(color: c.borderStrong)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 4)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface2,
      surfaceTintColor: Colors.transparent,
      textStyle: TextStyle(fontFamily: loomFont, fontSize: fontSize, color: c.text),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: c.borderStrong),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.bg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.borderStrong),
      ),
    ),
    // Primary: light button with dark text ("Executar").
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        disabledBackgroundColor: c.segment,
        disabledForegroundColor: c.textDim,
        textStyle: const TextStyle(
          fontFamily: loomFont,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        minimumSize: const Size(0, 30),
        shape: buttonShape,
      ),
    ),
    // Secondary: transparent with a strong border ("Windows", "Build").
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        textStyle: const TextStyle(fontFamily: loomFont, fontSize: 12.5),
        foregroundColor: c.text,
        side: BorderSide(color: c.borderStrong),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        minimumSize: const Size(0, 30),
        shape: buttonShape,
      ).copyWith(overlayColor: WidgetStatePropertyAll(c.hover)),
    ),
    // Tertiary: plain text ("+ Adicionar ação").
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.textSecondary,
        textStyle: const TextStyle(fontFamily: loomFont, fontSize: fontSize),
        minimumSize: const Size(0, 30),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: buttonShape,
      ).copyWith(overlayColor: WidgetStatePropertyAll(c.hover)),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        iconSize: 16,
        minimumSize: const Size(28, 28),
        padding: const EdgeInsets.all(6),
        foregroundColor: c.textSecondary,
        hoverColor: c.hover,
        shape: buttonShape,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.segment : c.surface2,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.textStrong : c.textMuted,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: c.border)),
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: loomFont, fontSize: 12)),
        shape: WidgetStatePropertyAll(buttonShape),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelStyle: const TextStyle(fontFamily: loomFont, fontSize: 12, fontWeight: FontWeight.w500),
      unselectedLabelStyle: const TextStyle(fontFamily: loomFont, fontSize: 12),
      labelColor: c.textStrong,
      unselectedLabelColor: c.textMuted,
      // Segmented look: the active tab is a filled pill.
      indicator: BoxDecoration(color: c.segment, borderRadius: BorderRadius.circular(6)),
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      overlayColor: WidgetStatePropertyAll(c.hover),
      tabAlignment: TabAlignment.fill,
      labelPadding: EdgeInsets.zero,
    ),
    listTileTheme: ListTileThemeData(
      dense: true,
      visualDensity: VisualDensity.compact,
      titleTextStyle: TextStyle(fontFamily: loomFont, fontSize: fontSize, color: c.text),
      subtitleTextStyle: TextStyle(fontFamily: loomFont, fontSize: 11, color: c.textMuted),
      iconColor: c.textSecondary,
      selectedColor: c.textStrong,
      selectedTileColor: c.selected,
    ),
    checkboxTheme: CheckboxThemeData(
      visualDensity: VisualDensity.compact,
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? scheme.primary : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll(scheme.onPrimary),
      side: BorderSide(color: c.textDim, width: 1.5),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? scheme.onPrimary : c.textMuted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? scheme.primary : c.surface2,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? scheme.primary : c.borderStrong,
      ),
      thumbIcon: const WidgetStatePropertyAll(null),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.surface2,
      contentTextStyle: TextStyle(fontFamily: loomFont, color: c.text, fontSize: fontSize),
      width: 480,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: c.borderStrong),
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(8),
      radius: const Radius.circular(8),
      thumbColor: WidgetStatePropertyAll(c.borderStrong),
    ),
  );
}
