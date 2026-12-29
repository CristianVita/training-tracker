// Port of the Kotlin app's ui/Dialogs.kt.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/store.dart';
import '../domain/schedule.dart';
import '../domain/welcome.dart';

Future<void> showDayDialog(BuildContext context, Store store, LocalDate date) =>
    showDialog(context: context, builder: (_) => DayDialog(store: store, date: date));

/// The add/edit dialog. With [existing] it renames that one day of [activity]; otherwise it covers a
/// date range, of a sport chosen in the dialog.
Future<void> showEventDialog(BuildContext context, Store store, LocalDate initialDate,
        {int? activity, Entry? existing}) =>
    showDialog(
      context: context,
      builder: (_) => EventDialog(store: store, initialDate: initialDate, activity: activity, existing: existing),
    );

/// Changes the training days and hours of a sport from a chosen date on, starting from today's; an
/// archived one is resumed. Without [activity], adds a sport.
Future<void> showProgramDialog(BuildContext context, Store store, LocalDate today, {int? activity}) =>
    showDialog(context: context, builder: (_) => ProgramDialog(store: store, today: today, activity: activity));

/// One day: for each sport, its answer and its stage, exam or vacation. Redraws as the store changes.
class DayDialog extends StatelessWidget {
  final Store store;
  final LocalDate date;

  const DayDialog({super.key, required this.store, required this.date});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: store.activities,
      builder: (context, activities, _) {
        final several = activities.length > 1;
        final sports = activities.where((a) => !a.archived || a.entryOn(date) != null).toList();
        final onVacation = sports.where((a) => a.entryOn(date)?.kind == Kind.vacation).toList();
        return AlertDialog(
          title: Text(formatDay(date)),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                for (final (i, a) in sports.indexed) ...[
                  if (several) ...[
                    if (i > 0) const Divider(height: 1),
                    Text(a.name, style: Theme.of(context).textTheme.titleMedium),
                  ],
                  if (a.entryOn(date)?.kind == Kind.vacation)
                    ..._vacation(context, a, several)
                  else
                    ..._answers(context, a, several),
                ],
                if (several && onVacation.length > 1)
                  TextButton(
                    onPressed: () async {
                      Navigator.pop(context);
                      for (final a in onVacation) {
                        await store.removeVacation(a.id, date);
                      }
                    },
                    child: const Text('Șterge vacanța la toate'),
                  ),
                if (several && sports.any((a) => !a.archived))
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => showEventDialog(context, store, date),
                      child: const Text('Adaugă eveniment', textAlign: TextAlign.center),
                    ),
                  ),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Gata'))],
        );
      },
    );
  }

  List<Widget> _vacation(BuildContext context, Activity activity, bool several) => [
        const Text('Vacanță — nu primești întrebări în această perioadă.'),
        TextButton(
          key: ValueKey('remove-vacation-${activity.id}'),
          onPressed: () {
            // With other sports below, the dialog stays for them.
            if (!several) Navigator.pop(context);
            store.removeVacation(activity.id, date);
          },
          child: const Text('Șterge vacanța'),
        ),
      ];

  List<Widget> _answers(BuildContext context, Activity activity, bool several) {
    final entry = activity.entryOn(date);
    final title = entry?.title;
    Widget chip(String label, Status status) => FilterChip(
          key: ValueKey('${status.name}-${activity.id}'),
          label: Text(label),
          selected: entry?.status == status,
          onSelected: (_) => store.setStatus(activity.id, date, status),
        );

    return [
      if (title != null) Text(title),
      Wrap(spacing: 6, runSpacing: 6, children: [chip('Am fost', Status.present), chip('N-am fost', Status.absent)]),
      chip('Nu s-a ținut', Status.notHeld),
      if (entry?.status != null)
        TextButton(
          onPressed: () => store.setStatus(activity.id, date, null),
          child: const Text('Șterge răspunsul'),
        ),
      // With several sports, adding is one button for all of them, at the bottom.
      if (!several || title != null)
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: () => showEventDialog(context, store, date,
                activity: activity.id, existing: title != null ? entry : null),
            child: Text(
              title != null ? 'Editează evenimentul' : 'Adaugă eveniment',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      if (title != null)
        TextButton(
          onPressed: () {
            if (!several) Navigator.pop(context);
            store.removeEvent(activity.id, date);
          },
          child: const Text('Șterge evenimentul'),
        ),
    ];
  }
}

class EventDialog extends StatefulWidget {
  final Store store;
  final LocalDate initialDate;
  final int? activity;
  final Entry? existing;

  const EventDialog({super.key, required this.store, required this.initialDate, this.activity, this.existing});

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

  late final List<Activity> _sports = widget.store.activities.value.where((a) => !a.archived).toList();

  /// The sport of the event.
  late int _sport = widget.activity ?? _sports.first.id;

  /// The sports on vacation: all, unless unticked.
  late final Set<int> _away = {for (final a in _sports) a.id};

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _save() {
    Navigator.pop(context);
    if (_kind == Kind.vacation) {
      widget.store.setVacation(_away, _from, _to);
    } else {
      widget.store.putEvent(_sport, _from, _to, _kind, _title.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    final vacation = _kind == Kind.vacation;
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
              if (isNew && _sports.length > 1) ...[
                Text(vacation ? 'Vacanță la:' : 'La ce sport:'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final a in _sports)
                      if (vacation)
                        FilterChip(
                          key: ValueKey('away-${a.id}'),
                          label: Text(a.name),
                          selected: _away.contains(a.id),
                          onSelected: (on) => setState(() => on ? _away.add(a.id) : _away.remove(a.id)),
                        )
                      else
                        ChoiceChip(
                          key: ValueKey('sport-${a.id}'),
                          label: Text(a.name),
                          selected: _sport == a.id,
                          onSelected: (_) => setState(() => _sport = a.id),
                        ),
                  ],
                ),
              ],
              if (!vacation)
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
            onPressed: (vacation ? _away.isNotEmpty : title.text.trim().isNotEmpty) ? _save : null,
            child: const Text('Salvează'),
          ),
        ),
      ],
    );
  }
}

/// What is wrong with [name] for the sport [id] (null for a new one), or null when it will do.
String? nameError(Store store, String name, int? id) {
  final wanted = name.trim().toLowerCase();
  if (wanted.isEmpty) return 'Scrie numele sportului.';
  final taken = store.activities.value.any((a) => a.id != id && a.name.toLowerCase() == wanted);
  return taken ? 'Ai deja un sport cu numele ăsta.' : null;
}

class ProgramDialog extends StatefulWidget {
  final Store store;
  final LocalDate today;
  final int? activity;

  const ProgramDialog({super.key, required this.store, required this.today, this.activity});

  @override
  State<ProgramDialog> createState() => _ProgramDialogState();
}

class _ProgramDialogState extends State<ProgramDialog> {
  late final Activity? _activity = widget.activity == null ? null : widget.store.activity(widget.activity!);

  late final Map<int, Slot> _days = {
    if (_activity case final activity?)
      ...activity.archived ? activity.program.lastDays : activity.program.periodOn(widget.today).days,
  };
  late LocalDate _from = widget.today;
  final _name = TextEditingController();

  /// How long a training takes: the other end of a day's hours follows from it.
  late int _minutes = _days.isEmpty ? 60 : _days[(_days.keys.toList()..sort()).first]!.minutes;
  late final _duration = TextEditingController(text: '$_minutes');

  @override
  void dispose() {
    _name.dispose();
    _duration.dispose();
    super.dispose();
  }

  /// Every ticked day keeps its start and gets the new length. A field being typed in, empty or
  /// zero, changes nothing.
  void _setDuration(String text) {
    final minutes = int.tryParse(text) ?? 0;
    if (minutes <= 0) return;
    setState(() {
      _minutes = minutes;
      _days.updateAll((day, slot) => Slot.starting(slot.start, minutes));
    });
  }

  /// A newly ticked day gets the hours of the first ticked one.
  void _toggle(int day, bool on) => setState(() {
        if (!on) {
          _days.remove(day);
        } else {
          final ticked = _days.keys.toList()..sort();
          _days[day] = ticked.isEmpty
              ? Slot.starting(Program.standard.periods.first.days.values.first.start, _minutes)
              : _days[ticked.first]!;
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
      if (start) {
        _days[day] = Slot.starting(time, _minutes);
      } else {
        // An end before the start moves the start.
        _days[day] = slot.start.isBefore(time) ? Slot(slot.start, time) : Slot.ending(time, _minutes);
      }
    });
  }

  /// The ticked days that run into another sport. Allowed: the user chooses on the day.
  List<String> get _clashes => [
        for (final day in _days.keys.toList()..sort())
          for (final other in widget.store.activities.value)
            if (!other.archived && other.id != widget.activity)
              if (other.program.periodOn(_from).days[day] case final slot? when slot.overlaps(_days[day]!))
                '${weekdayName(day)} se suprapune cu ${other.name} (${slot.start}–${slot.end}).',
      ];

  void _save() {
    final navigator = Navigator.of(context);
    navigator.pop();
    final activity = _activity;
    if (activity == null) {
      widget.store.addActivity(_name.text.trim(), _from, _days);
    } else if (activity.archived) {
      final welcome = welcomeBack(activity, _from);
      widget.store.resume(activity.id, _from, _days);
      if (welcome != null) _greet(navigator.context, welcome);
    } else {
      widget.store.setProgram(activity.id, activity.program.withPeriod(_from, _days));
    }
  }

  @override
  Widget build(BuildContext context) {
    final activity = _activity;
    final error = _days.isEmpty ? 'Alege cel puțin o zi.' : null;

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
      title: Text(activity == null
          ? 'Sport nou'
          : activity.archived
              ? 'Reia „${activity.name}”'
              : 'Programul'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (activity == null)
                ValueListenableBuilder(
                  valueListenable: _name,
                  builder: (context, value, _) => TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'Numele sportului',
                      border: const OutlineInputBorder(),
                      errorText: value.text.isEmpty ? null : nameError(widget.store, value.text, null),
                    ),
                  ),
                ),
              if (activity == null) const SizedBox(height: 12),
              // Room for the label, which sits on the border and would be cut off.
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('duration'),
                controller: _duration,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                decoration: const InputDecoration(
                  labelText: 'Cât durează o ședință?',
                  suffixText: 'minute',
                  border: OutlineInputBorder(),
                ),
                onChanged: _setDuration,
              ),
              const SizedBox(height: 4),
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
              if (error != null) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              for (final clash in _clashes) ...[
                const SizedBox(height: 8),
                Text(clash, style: TextStyle(color: Theme.of(context).colorScheme.tertiary)),
              ],
              const SizedBox(height: 12),
              _DateButton('De la', _from, (date) => setState(() => _from = date)),
              const SizedBox(height: 8),
              Text(activity == null
                  ? 'Te întreb despre antrenamente începând cu această dată.'
                  : 'Zilele dinaintea acestei date păstrează programul de până acum.'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Renunță')),
        ValueListenableBuilder(
          valueListenable: _name,
          builder: (context, name, _) => TextButton(
            onPressed: error == null && (activity != null || nameError(widget.store, name.text, null) == null)
                ? _save
                : null,
            child: const Text('Salvează'),
          ),
        ),
      ],
    );
  }
}

Future<void> _greet(BuildContext context, String message) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(message),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );

class RenameDialog extends StatefulWidget {
  final Store store;
  final Activity activity;

  const RenameDialog({super.key, required this.store, required this.activity});

  @override
  State<RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<RenameDialog> {
  late final _name = TextEditingController(text: widget.activity.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _name,
      builder: (context, value, _) {
        final error = nameError(widget.store, value.text, widget.activity.id);
        return AlertDialog(
          title: const Text('Redenumește'),
          content: TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Numele sportului',
              border: const OutlineInputBorder(),
              errorText: error,
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Renunță')),
            TextButton(
              onPressed: error != null
                  ? null
                  : () {
                      Navigator.pop(context);
                      widget.store.renameActivity(widget.activity.id, value.text.trim());
                    },
              child: const Text('Salvează'),
            ),
          ],
        );
      },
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
