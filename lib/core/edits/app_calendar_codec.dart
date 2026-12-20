// The calendar of Flutteryx apps: a month grid with colors, shapes and
// sizes edited in the panel, plain Flutter (month and weekday names from
// MaterialLocalizations), written into the app as
// `lib/widgets/app_calendar.dart`.

const appCalendarFile = 'lib/widgets/app_calendar.dart';

/// Code inserted by Adicionar › Calendário.
const appCalendarTemplate =
    'AppCalendar(onDateSelected: (date) async {}, width: 320, borderRadius: 12, '
    'showOutsideDays: true, highlightToday: true)';

const appCalendarSource = r'''
import 'package:flutter/material.dart';

/// A month calendar (written by Flutteryx; edit it in the Flutteryx panel).
/// Tapping a day selects it and calls [onDateSelected].
class AppCalendar extends StatefulWidget {
  const AppCalendar({
    super.key,
    this.initialDate,
    this.firstDate,
    this.lastDate,
    this.onDateSelected,
    this.onChanged,
    this.width,
    this.backgroundColor,
    this.headerColor,
    this.headerTextColor,
    this.textColor,
    this.weekdayColor,
    this.weekendColor,
    this.selectedColor,
    this.selectedTextColor,
    this.todayColor,
    this.borderColor,
    this.borderRadius = 12,
    this.borderWidth = 1,
    this.dayRadius = 20,
    this.daySize = 40,
    this.fontSize = 14,
    this.headerFontSize = 16,
    this.padding = 12,
    this.showOutsideDays = true,
    this.highlightToday = true,
    this.elevation = 0,
  });

  final DateTime? initialDate;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final Future<void> Function(DateTime date)? onDateSelected;

  /// Keeps the picked day in the page (its "data selecionada"), before
  /// [onDateSelected] runs.
  final ValueChanged<DateTime>? onChanged;
  final double? width;
  final Color? backgroundColor;
  final Color? headerColor;
  final Color? headerTextColor;
  final Color? textColor;
  final Color? weekdayColor;
  final Color? weekendColor;
  final Color? selectedColor;
  final Color? selectedTextColor;
  final Color? todayColor;
  final Color? borderColor;
  final double borderRadius;
  final double borderWidth;

  /// Corner radius of a day (half of [daySize] = circle, 0 = square).
  final double dayRadius;
  final double daySize;
  final double fontSize;
  final double headerFontSize;
  final double padding;
  final bool showOutsideDays;
  final bool highlightToday;
  final double elevation;

  @override
  State<AppCalendar> createState() => _AppCalendarState();
}

class _AppCalendarState extends State<AppCalendar> {
  late DateTime _month;
  DateTime? _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialDate;
    final base = widget.initialDate ?? DateTime.now();
    _month = DateTime(base.year, base.month);
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool _enabled(DateTime d) =>
      (widget.firstDate == null || !d.isBefore(DateUtils.dateOnly(widget.firstDate!))) &&
      (widget.lastDate == null || !d.isAfter(DateUtils.dateOnly(widget.lastDate!)));

  void _move(int months) => setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final loc = MaterialLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = w.textColor ?? scheme.onSurface;
    final selected = w.selectedColor ?? scheme.primary;
    final today = DateUtils.dateOnly(DateTime.now());
    final first = loc.firstDayOfWeekIndex; // 0 = Sunday
    final offset = (DateTime(_month.year, _month.month).weekday % 7 - first + 7) % 7;
    final start = DateTime(_month.year, _month.month, 1 - offset);
    final weekdays = [for (var i = 0; i < 7; i++) loc.narrowWeekdays[(first + i) % 7]];

    Widget day(DateTime d) {
      final inMonth = d.month == _month.month;
      if (!inMonth && !w.showOutsideDays) return SizedBox(width: w.daySize, height: w.daySize);
      final isSel = _selected != null && _sameDay(d, _selected!);
      final isToday = w.highlightToday && _sameDay(d, today);
      final enabled = _enabled(d);
      final weekend = d.weekday == DateTime.saturday || d.weekday == DateTime.sunday;
      var color = weekend && w.weekendColor != null ? w.weekendColor! : text;
      if (!inMonth || !enabled) color = color.withValues(alpha: 0.35);
      if (isSel) color = w.selectedTextColor ?? scheme.onPrimary;
      return InkWell(
        borderRadius: BorderRadius.circular(w.dayRadius),
        onTap: !enabled
            ? null
            : () async {
                setState(() {
                  _selected = d;
                  if (!inMonth) _month = DateTime(d.year, d.month);
                });
                w.onChanged?.call(d);
                await w.onDateSelected?.call(d);
              },
        child: Container(
          width: w.daySize,
          height: w.daySize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSel ? selected : null,
            borderRadius: BorderRadius.circular(w.dayRadius),
            border: isToday && !isSel
                ? Border.all(color: w.todayColor ?? selected, width: 1.5)
                : null,
          ),
          child: Text(
            '${d.day}',
            style: TextStyle(
              color: color,
              fontSize: w.fontSize,
              fontWeight: isSel || isToday ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      );
    }

    final header = Container(
      color: w.headerColor,
      padding: EdgeInsets.fromLTRB(w.padding, w.padding / 2, w.padding / 2, w.padding / 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              loc.formatMonthYear(_month),
              style: TextStyle(
                color: w.headerTextColor ?? text,
                fontSize: w.headerFontSize,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            color: w.headerTextColor ?? text,
            onPressed: () => _move(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            color: w.headerTextColor ?? text,
            onPressed: () => _move(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );

    return SizedBox(
      width: w.width,
      child: Material(
        color: w.backgroundColor ?? scheme.surface,
        elevation: w.elevation,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(w.borderRadius),
          side: w.borderWidth > 0
              ? BorderSide(color: w.borderColor ?? scheme.outlineVariant, width: w.borderWidth)
              : BorderSide.none,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Padding(
              padding: EdgeInsets.fromLTRB(w.padding, 0, w.padding, w.padding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      for (final d in weekdays)
                        SizedBox(
                          width: w.daySize,
                          child: Center(
                            child: Text(
                              d,
                              style: TextStyle(
                                color: w.weekdayColor ?? text.withValues(alpha: 0.6),
                                fontSize: w.fontSize - 2,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (var week = 0; week < 6; week++)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        for (var i = 0; i < 7; i++)
                          day(DateTime(start.year, start.month, start.day + week * 7 + i)),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
''';
