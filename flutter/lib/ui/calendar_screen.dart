// Port of the Kotlin app's ui/CalendarScreen.kt.
import 'package:flutter/material.dart';

import '../data/store.dart';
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

  void _show(int year, int month) {
    final d = LocalDate(year, month, 1);
    setState(() => _shown = YearMonth(d.year, d.month));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final store = widget.store;
    final entries = store.entries.value;
    final program = store.program.value;
    final today = LocalDate.fromDateTime(widget.now);
    final byDate = {for (final e in entries) e.date: e};
    final pendingDays = {
      for (final q in Schedule.due(entries, store.trackingStart, widget.now, store.reminderTime, program)) q.date,
    };

    return SingleChildScrollView(
      // The bottom space keeps the last rows clear of the add button.
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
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
          _monthGrid(byDate, pendingDays, today),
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
          Text('Pe luni în ${_shown.year}', style: text.titleMedium),
          _yearSummary(entries, today),
        ],
      ),
    );
  }

  Widget _monthGrid(Map<LocalDate, Entry> byDate, Set<LocalDate> pendingDays, LocalDate today) {
    final style = Theme.of(context).textTheme.labelMedium;
    final cells = <LocalDate?>[
      for (var i = 1; i < _shown.atDay(1).weekday; i++) null,
      for (var day = 1; day <= _shown.atEndOfMonth().day; day++) _shown.atDay(day),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }

    Widget cell(LocalDate? date) {
      if (date == null) return const SizedBox.shrink();
      return DayCell(
        key: ValueKey(date),
        date: date,
        entry: byDate[date],
        training: widget.store.program.value.isTrainingDay(date),
        pending: pendingDays.contains(date),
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

  Widget _yearSummary(List<Entry> entries, LocalDate today) {
    final year = _shown.year;
    return Column(
      children: [
        for (var month = 1; month <= 12; month++)
          if (Schedule.monthStats(entries, YearMonth(year, month), widget.store.program.value) case final stats
              when stats.answered > 0 || (year == today.year && month == today.month))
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
      ],
    );
  }
}

/// One day of the month grid, colored by what is recorded for it.
class DayCell extends StatelessWidget {
  final LocalDate date;
  final Entry? entry;
  final bool training;
  final bool pending;
  final bool isToday;
  final VoidCallback onTap;

  const DayCell({
    super.key,
    required this.date,
    required this.entry,
    required this.training,
    required this.pending,
    required this.isToday,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final statusColor = switch (entry?.status) {
      Status.present => presentColor,
      Status.absent => absentColor,
      Status.notHeld => entry?.kind == Kind.vacation ? vacationColor : notHeldColor,
      null => null,
    };
    final isExam = entry?.kind == Kind.exam;
    // A training day with no answer yet: never filled, so it can't be confused with an actual
    // "Nu s-a ținut" answer (solid grey). It only gets a thin outline, further down.
    final plannedTraining = statusColor == null && training;
    final background = statusColor ?? (isExam ? examColor : Colors.transparent);
    final markColor = statusColor != null
        ? Colors.white
        : isExam
            ? onExamColor
            : null;
    final BorderSide border;
    if (isExam && statusColor != null) {
      // An answered exam keeps its attendance color, so the gold ring is what marks it as an exam.
      border = const BorderSide(color: examColor, width: 3);
    } else if (pending) {
      border = const BorderSide(color: absentColor, width: 2);
    } else if (isToday) {
      border = BorderSide(color: colors.primary, width: 2);
    } else if (plannedTraining) {
      border = BorderSide(color: colors.outline);
    } else {
      border = BorderSide.none;
    }

    return Material(
      color: background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: border),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Text(
              '${date.day}',
              style: TextStyle(
                color: markColor ?? colors.onSurface,
                fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            if (entry?.title != null)
              Positioned(
                bottom: 4,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(color: markColor ?? colors.primary, shape: BoxShape.circle),
                ),
              ),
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
