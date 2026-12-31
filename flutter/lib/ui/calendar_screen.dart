// Port of the Kotlin app's ui/CalendarScreen.kt.
import 'package:flutter/material.dart';

import '../data/store.dart';
import '../domain/pauses.dart';
import '../domain/schedule.dart';
import 'dialogs.dart';
import 'theme.dart';

class CalendarScreen extends StatefulWidget {
  final Store store;
  final DateTime now;

  const CalendarScreen({super.key, required this.store, required this.now});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late YearMonth _shown = YearMonth(widget.now.year, widget.now.month);

  /// The one sport shown; null shows them all together.
  int? _only;

  void _show(int year, int month) {
    final d = LocalDate(year, month, 1);
    setState(() => _shown = YearMonth(d.year, d.month));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final store = widget.store;
    final activities = store.activities.value;
    // The chosen sport may have been deleted since.
    final only = store.activity(_only ?? -1);
    final shown = only == null ? activities : [only];
    final today = LocalDate.fromDateTime(widget.now);
    final pending = {
      for (final a in shown)
        for (final q in Schedule.dueFor(a, widget.now, store.reminderTime)) (a.id, q.date),
    };

    return SingleChildScrollView(
      // The bottom space keeps the last rows clear of the add button.
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (activities.length > 1)
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const ValueKey('filter-all'),
                  label: const Text('Toate'),
                  selected: only == null,
                  onSelected: (_) => setState(() => _only = null),
                ),
                for (final a in activities)
                  ChoiceChip(
                    key: ValueKey('filter-${a.id}'),
                    label: Text(a.archived ? '${a.name} (arhivat)' : a.name),
                    selected: only?.id == a.id,
                    onSelected: (_) => setState(() => _only = a.id),
                  ),
              ],
            ),
          Row(
            children: [
              IconButton(
                tooltip: 'Luna anterioară',
                onPressed: () => _show(_shown.year, _shown.month - 1),
                icon: const Icon(Icons.keyboard_arrow_left),
              ),
              Expanded(
                child: Text(formatMonth(_shown.atDay(1)), style: text.titleLarge, textAlign: TextAlign.center),
              ),
              IconButton(
                tooltip: 'Luna următoare',
                onPressed: () => _show(_shown.year, _shown.month + 1),
                icon: const Icon(Icons.keyboard_arrow_right),
              ),
            ],
          ),
          _monthGrid(shown, pending, today),
          for (final a in shown)
            for (final label in pauseLabels(a, _shown, today))
              Text(activities.length > 1 ? '${a.name} · $label' : label, style: text.bodySmall),
          if (shown.length > 1)
            Text(
              'Într-o zi cu mai multe sporturi, pătratul e împărțit în benzi, de la stânga la dreapta: '
              '${shown.map((a) => a.name).join(', ')}.',
              style: text.bodySmall,
            ),
          const Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _LegendItem(presentColor, 'Am fost'),
              _LegendItem(absentColor, 'N-am fost'),
              _LegendItem(notHeldColor, 'Nu s-a ținut'),
              _LegendItem(examColor, 'Eveniment important'),
              _LegendItem(vacationColor, 'Vacanță'),
            ],
          ),
          for (final a in shown) ...[
            Text('Pe luni în ${_shown.year}${shown.length > 1 ? ' · ${a.name}' : ''}', style: text.titleMedium),
            _yearSummary(a, today),
          ],
        ],
      ),
    );
  }

  Widget _monthGrid(List<Activity> shown, Set<(int, LocalDate)> pending, LocalDate today) {
    final style = Theme.of(context).textTheme.labelMedium;
    final cells = <LocalDate?>[
      for (var i = 1; i < _shown.atDay(1).weekday; i++) null,
      for (var day = 1; day <= _shown.atEndOfMonth().day; day++) _shown.atDay(day),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final byDate = {
      for (final a in shown) a.id: {for (final e in a.entries) e.date: e},
    };
    final since = {for (final a in shown) a.id: a.since};

    Widget cell(LocalDate? date) {
      if (date == null) return const SizedBox.shrink();
      // A sport has a place on the days it trains or has something recorded.
      final sports = [
        for (final a in shown)
          if (byDate[a.id]![date] != null || (!date.isBefore(since[a.id]!) && a.program.isTrainingDay(date)))
            DaySport(
              entry: byDate[a.id]![date],
              training: a.program.isTrainingDay(date),
              pending: pending.contains((a.id, date)),
            ),
      ];
      return DayCell(
        key: ValueKey(date),
        date: date,
        sports: sports,
        isToday: date == today,
        onTap: () => showDayDialog(context, widget.store, date),
      );
    }

    return Column(
      spacing: 4,
      children: [
        Row(
          spacing: 4,
          children: [
            for (var day = DateTime.monday; day <= DateTime.sunday; day++)
              Expanded(child: Text(shortWeekday(day), textAlign: TextAlign.center, style: style)),
          ],
        ),
        for (var week = 0; week < cells.length; week += 7)
          Row(
            spacing: 4,
            children: [
              for (final date in cells.sublist(week, week + 7)) Expanded(child: AspectRatio(aspectRatio: 1, child: cell(date))),
            ],
          ),
      ],
    );
  }

  Widget _yearSummary(Activity activity, LocalDate today) {
    final year = _shown.year;
    final since = activity.since;
    return Column(
      children: [
        for (var month = 1; month <= 12; month++)
          if (Schedule.monthStats(activity.entries, YearMonth(year, month), activity.program, since: since)
              case final stats
              when stats.answered > 0 || (!activity.archived && year == today.year && month == today.month))
            InkWell(
              onTap: () => _show(year, month),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(child: Text(formatMonthName(LocalDate(year, month, 1)))),
                    Text('${stats.present} / ${stats.scheduled}'),
                    const SizedBox(width: 16),
                    Text('${stats.percent}%', style: const TextStyle(fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
            ),
        // Apart from the months, so it can't be read as part of the percentages.
        for (final row in yearPauses(activity, year, today))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(row, style: Theme.of(context).textTheme.bodySmall),
            ),
          ),
      ],
    );
  }
}

/// What one sport has on a day of the calendar.
class DaySport {
  final Entry? entry;
  final bool training;
  final bool pending;

  const DaySport({required this.entry, required this.training, required this.pending});

  Color? get statusColor => switch (entry?.status) {
        Status.present => presentColor,
        Status.absent => absentColor,
        Status.notHeld => entry?.kind == Kind.vacation ? vacationColor : notHeldColor,
        null => null,
      };

  bool get isExam => entry?.kind == Kind.exam;

  /// The color it fills its part of the day with, if any.
  Color? get fill => statusColor ?? (isExam ? examColor : null);
}

/// One day of the month grid, colored by what is recorded for it; with several sports, one vertical
/// stripe for each.
class DayCell extends StatelessWidget {
  final LocalDate date;
  final List<DaySport> sports;
  final bool isToday;
  final VoidCallback onTap;

  const DayCell({
    super.key,
    required this.date,
    required this.sports,
    required this.isToday,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final split = sports.length > 1;
    final one = sports.length == 1 ? sports.single : null;
    // A training day with no answer yet is never filled, so it can't be confused with an actual
    // "Nu s-a ținut" answer (solid grey). It only gets a thin outline, further down.
    final background = one?.fill ?? Colors.transparent;
    final markColor = one?.statusColor != null
        ? Colors.white
        : one?.isExam == true
            ? onExamColor
            : null;
    final BorderSide border;
    if (sports.any((s) => s.isExam && s.statusColor != null)) {
      // An answered exam keeps its attendance color, so the gold ring is what marks it as an exam.
      border = const BorderSide(color: examColor, width: 3);
    } else if (sports.any((s) => s.pending)) {
      border = const BorderSide(color: absentColor, width: 2);
    } else if (isToday) {
      border = BorderSide(color: colors.primary, width: 2);
    } else if (sports.any((s) => s.training && s.fill == null)) {
      border = BorderSide(color: colors.outline);
    } else {
      border = BorderSide.none;
    }

    Widget dot(Color color) => Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
    Widget number(Color color) => Text(
          '${date.day}',
          style: TextStyle(color: color, fontWeight: isToday ? FontWeight.bold : FontWeight.normal),
        );

    return Material(
      color: background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: border),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (split)
              Positioned.fill(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 2,
                  children: [
                    for (final sport in sports)
                      Expanded(
                        child: ColoredBox(
                          color: sport.fill ?? Colors.transparent,
                          child: sport.entry?.title == null
                              ? null
                              : Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: dot(sport.statusColor != null
                                        ? Colors.white
                                        : sport.isExam
                                            ? onExamColor
                                            : colors.primary),
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            // Over stripes of different colors, the number needs a background of its own.
            if (split && sports.any((s) => s.fill != null))
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(8)),
                child: number(colors.onSurface),
              )
            else
              number(markColor ?? colors.onSurface),
            if (one?.entry?.title != null) Positioned(bottom: 4, child: dot(markColor ?? colors.primary)),
          ],
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem(this.color, this.label);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
