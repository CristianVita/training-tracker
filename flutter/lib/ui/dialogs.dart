// Port of the Kotlin app's ui/Dialogs.kt.
import 'package:flutter/material.dart';

import '../data/store.dart';
import '../domain/schedule.dart';

Future<void> showDayDialog(BuildContext context, Store store, LocalDate date) =>
    showDialog(context: context, builder: (_) => DayDialog(store: store, date: date));

/// The add/edit dialog. With [existing] it renames that one day; otherwise it covers a date range.
Future<void> showEventDialog(BuildContext context, Store store, LocalDate initialDate, {Entry? existing}) =>
    showDialog(context: context, builder: (_) => EventDialog(store: store, initialDate: initialDate, existing: existing));

/// Changes the training days and hours from a chosen date on, starting from today's.
Future<void> showProgramDialog(BuildContext context, Store store, LocalDate today) =>
    showDialog(context: context, builder: (_) => ProgramDialog(store: store, today: today));

/// One day: its answer and its stage, exam or vacation. Redraws as the store changes.
class DayDialog extends StatelessWidget {
  final Store store;
  final LocalDate date;

  const DayDialog({super.key, required this.store, required this.date});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: store.entries,
      builder: (context, entries, _) {
        final entry = entries.where((e) => e.date == date).firstOrNull;
        return AlertDialog(
          title: Text(formatDay(date)),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: entry?.kind == Kind.vacation ? _vacation(context) : _answers(context, entry),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Gata'))],
        );
      },
    );
  }

  List<Widget> _vacation(BuildContext context) => [
        const Text('Vacanță — nu primești întrebări în această perioadă.'),
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            store.removeVacation(date);
          },
          child: const Text('Șterge vacanța'),
        ),
      ];

  List<Widget> _answers(BuildContext context, Entry? entry) {
    final title = entry?.title;
    Widget chip(String label, Status status) => FilterChip(
          label: Text(label),
          selected: entry?.status == status,
          onSelected: (_) => store.setStatus(date, status),
        );

    return [
      if (title != null) Text(title),
      Wrap(spacing: 6, runSpacing: 6, children: [chip('Am fost', Status.present), chip('N-am fost', Status.absent)]),
      chip('Nu s-a ținut', Status.notHeld),
      if (entry?.status != null)
        TextButton(onPressed: () => store.setStatus(date, null), child: const Text('Șterge răspunsul')),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: () => showEventDialog(context, store, date, existing: title != null ? entry : null),
          child: Text(
            title != null ? 'Editează evenimentul' : 'Adaugă eveniment',
            textAlign: TextAlign.center,
          ),
        ),
      ),
      if (title != null)
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            store.removeEvent(date);
          },
          child: const Text('Șterge evenimentul'),
        ),
    ];
  }
}

class EventDialog extends StatefulWidget {
  final Store store;
  final LocalDate initialDate;
  final Entry? existing;

  const EventDialog({super.key, required this.store, required this.initialDate, this.existing});

  @override
  State<EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends State<EventDialog> {
  late Kind _kind = switch (widget.existing?.kind) {
    null || Kind.training => Kind.stage,
    final kind => kind,
  };
  late final _title = TextEditingController(text: widget.existing?.title);
  late LocalDate _from = widget.initialDate;
  late LocalDate _to = widget.initialDate;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _save() {
    Navigator.pop(context);
    if (_kind == Kind.vacation) {
      widget.store.setVacation(_from, _to);
    } else {
      widget.store.putEvent(_from, _to, _kind, _title.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    Widget chip(String label, Kind kind) => FilterChip(
          label: Text(label),
          selected: _kind == kind,
          onSelected: (_) => setState(() => _kind = kind),
        );

    return AlertDialog(
      title: Text(isNew ? 'Adaugă' : 'Editează'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  chip('Eveniment', Kind.stage),
                  chip('Eveniment important', Kind.exam),
                  if (isNew) chip('Vacanță', Kind.vacation),
                ],
              ),
              if (_kind != Kind.vacation)
                TextField(
                  controller: _title,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nume, de ex. Stagiu',
                    border: OutlineInputBorder(),
                  ),
                )
              else
                const Text('Nu primești întrebări zilnice în acest interval. Reîncepe automat după ultima zi.'),
              if (isNew) ...[
                _DateButton('De la', _from, (date) {
                  setState(() {
                    _from = date;
                    if (_to.isBefore(date)) _to = date;
                  });
                }),
                _DateButton('Până la', _to, (date) {
                  setState(() => _to = date.isBefore(_from) ? _from : date);
                }),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Renunță')),
        ValueListenableBuilder(
          valueListenable: _title,
          builder: (context, title, _) => TextButton(
            onPressed: _kind == Kind.vacation || title.text.trim().isNotEmpty ? _save : null,
            child: const Text('Salvează'),
          ),
        ),
      ],
    );
  }
}

class ProgramDialog extends StatefulWidget {
  final Store store;
  final LocalDate today;

  const ProgramDialog({super.key, required this.store, required this.today});

  @override
  State<ProgramDialog> createState() => _ProgramDialogState();
}

class _ProgramDialogState extends State<ProgramDialog> {
  late final Map<int, Slot> _days = {...widget.store.program.value.periodOn(widget.today).days};
  late LocalDate _from = widget.today;

  /// A newly ticked day gets the hours of the first ticked one.
  void _toggle(int day, bool on) => setState(() {
        if (!on) {
          _days.remove(day);
        } else {
          final ticked = _days.keys.toList()..sort();
          _days[day] = ticked.isEmpty ? Program.standard.periods.first.days.values.first : _days[ticked.first]!;
        }
      });

  Future<void> _pick(int day, {required bool start}) async {
    final slot = _days[day]!;
    final current = start ? slot.start : slot.end;
    final picked = await showTimePicker(
      context: context,
      helpText: start ? 'Ora de început' : 'Ora de sfârșit',
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    final time = LocalTime(picked.hour, picked.minute);
    setState(() {
      if (!start) {
        _days[day] = Slot(slot.start, time);
      } else if (time.isBefore(slot.end)) {
        _days[day] = Slot(time, slot.end);
      } else {
        // Moved past the end: keep an hour of training, without crossing midnight.
        _days[day] = Slot(time, time.hour == 23 ? const LocalTime(23, 59) : LocalTime(time.hour + 1, time.minute));
      }
    });
  }

  void _save() {
    Navigator.pop(context);
    widget.store.setProgram(widget.store.program.value.withPeriod(_from, _days));
  }

  @override
  Widget build(BuildContext context) {
    final error = _days.isEmpty
        ? 'Alege cel puțin o zi.'
        : _days.values.any((slot) => !slot.isValid)
            ? 'Ora de sfârșit trebuie să fie după cea de început.'
            : null;

    Widget time(int day, LocalTime value, {required bool start}) => TextButton(
          key: ValueKey('${start ? 'start' : 'end'}-$day'),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            minimumSize: const Size(48, 40),
          ),
          onPressed: () => _pick(day, start: start),
          child: Text('$value'),
        );

    return AlertDialog(
      title: const Text('Programul'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var day = DateTime.monday; day <= DateTime.sunday; day++)
                Row(
                  children: [
                    Checkbox(
                      key: ValueKey('day-$day'),
                      value: _days.containsKey(day),
                      semanticLabel: weekdayName(day),
                      onChanged: (on) => _toggle(day, on!),
                    ),
                    Expanded(child: Text(weekdayName(day), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (_days[day] case final slot?) ...[
                      time(day, slot.start, start: true),
                      const Text('–'),
                      time(day, slot.end, start: false),
                    ],
                  ],
                ),
              const SizedBox(height: 12),
              _DateButton('De la', _from, (date) => setState(() => _from = date)),
              const SizedBox(height: 8),
              const Text('Zilele dinaintea acestei date păstrează programul de până acum.'),
              if (error != null) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Renunță')),
        TextButton(onPressed: error == null ? _save : null, child: const Text('Salvează')),
      ],
    );
  }
}

class _DateButton extends StatelessWidget {
  final String label;
  final LocalDate date;
  final ValueChanged<LocalDate> onPicked;

  const _DateButton(this.label, this.date, this.onPicked);

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: DateTime(date.year, date.month, date.day),
          firstDate: DateTime(2000),
          lastDate: DateTime(2100, 12, 31),
        );
        if (picked != null) onPicked(LocalDate.fromDateTime(picked));
      },
      child: Text('$label: ${formatDay(date)} ${date.year}', textAlign: TextAlign.center),
    );
  }
}
