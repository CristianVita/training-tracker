// Port of the Kotlin app's ui/SettingsScreen.kt.
import 'package:flutter/material.dart';

import '../data/auto_backup.dart';
import '../data/backup_files.dart';
import '../data/store.dart';
import '../domain/schedule.dart';
import '../reminder/reminders.dart';
import 'dialogs.dart';

class SettingsScreen extends StatefulWidget {
  final Store store;
  final LocalDate today;
  final BackupFiles files;

  final Reminders reminders;
  final AutoBackup? autoBackup;
  final Future<bool> Function()? requestCalendar;

  const SettingsScreen({
    super.key,
    required this.store,
    required this.today,
    required this.files,
    required this.reminders,
    this.autoBackup,
    this.requestCalendar,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  void _say(ScaffoldMessengerState messenger, String message) =>
      messenger.showSnackBar(SnackBar(content: Text(message)));

  Future<void> _pickTime() async {
    final current = widget.store.reminderTime;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    await widget.store.setReminderTime(LocalTime(picked.hour, picked.minute));
    await widget.reminders.schedule();
    if (mounted) setState(() {});
  }

  Future<bool> _confirm(String title, String content, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(content),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Renunță')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
          ],
        ),
      ) ==
      true;

  Future<void> _removePeriod(Activity activity, LocalDate from) async {
    final confirmed = await _confirm(
      'Ștergi perioada?',
      'Din ${formatDay(from)} ${from.year} se va aplica programul dinainte, '
          'iar statisticile se recalculează. Răspunsurile rămân.',
      'Șterge',
    );
    if (confirmed) await widget.store.setProgram(activity.id, activity.program.without(from));
  }

  Future<void> _archive(Activity activity) async {
    final confirmed = await _confirm(
      'Arhivezi „${activity.name}”?',
      'Nu mai primești întrebări despre el. Istoricul rămâne și îl poți relua oricând.',
      'Arhivează',
    );
    if (confirmed) await widget.store.archive(activity.id, widget.today);
  }

  Future<void> _delete(Activity activity) async {
    var copyFirst = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text('Ștergi „${activity.name}”?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Dispare definitiv, cu tot istoricul și statisticile lui.'),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Salvează mai întâi o copie'),
                value: copyFirst,
                onChanged: (on) => setState(() => copyFirst = on!),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Renunță')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Șterge definitiv')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    // A copy that was asked for and not made keeps the sport.
    if (copyFirst && !await _export()) return;
    await widget.store.deleteActivity(activity.id);
  }

  /// A sport: the program in effect today, then every period once it has been changed.
  Widget _sport(Activity activity) {
    final text = Theme.of(context).textTheme;
    final program = activity.program;
    final several = widget.store.activities.value.length > 1;
    String since(LocalDate? from) => from == null ? 'De la început' : 'Din ${formatDay(from)} ${from.year}';
    return Card.outlined(
      key: ValueKey('activity-${activity.id}'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(activity.name, style: text.titleMedium)),
                PopupMenuButton<VoidCallback>(
                  tooltip: 'Opțiuni pentru ${activity.name}',
                  onSelected: (run) => run(),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: () => showDialog<void>(
                        context: this.context,
                        builder: (_) => RenameDialog(store: widget.store, activity: activity),
                      ),
                      child: const Text('Redenumește'),
                    ),
                    if (!activity.archived)
                      PopupMenuItem(value: () => _archive(activity), child: const Text('Arhivează')),
                    if (several) PopupMenuItem(value: () => _delete(activity), child: const Text('Șterge')),
                  ],
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(activity.archived
                      ? 'Arhivat ${since(program.periods.last.from).toLowerCase()}'
                      : program.periodOn(widget.today).describe()),
                  if (program.periods.length > 1)
                    for (final period in program.periods)
                      Row(
                        children: [
                          Expanded(
                            child: Text('${since(period.from)}:\n${period.describe()}', style: text.bodySmall),
                          ),
                          if (period.from case final from?)
                            IconButton(
                              tooltip: 'Șterge perioada',
                              onPressed: () => _removePeriod(activity, from),
                              icon: const Icon(Icons.delete_outline),
                            ),
                        ],
                      ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    key: ValueKey('program-${activity.id}'),
                    onPressed: () =>
                        showProgramDialog(context, widget.store, widget.today, activity: activity.id),
                    child: Text(activity.archived ? 'Reia activitatea' : 'Schimbă programul'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleCalendar() async {
    final messenger = ScaffoldMessenger.of(context);
    final turnOn = !widget.store.calendarCheck;
    if (turnOn && !await widget.requestCalendar!()) {
      _say(messenger, 'Fără acces la calendar, verificarea nu poate porni');
      return;
    }
    await widget.store.setCalendarCheck(turnOn);
    await widget.reminders.schedule();
    if (mounted) setState(() {});
  }

  Future<void> _startAutoBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.autoBackup!.start();
    } catch (_) {
      _say(messenger, 'Locul ales nu permite copii automate');
    }
  }

  String _backupText(BackupStatus backup) {
    final last = backup.lastSuccess;
    if (backup.failed) {
      return 'Ultima încercare nu a reușit. Dacă mesajul rămâne, oprește copia automată și pornește-o din nou.';
    }
    if (last == null) return 'Se salvează prima copie…';
    return 'Ultima copie: ${formatDay(LocalDate.fromDateTime(last))}, ora ${formatTime(last)}';
  }

  /// Whether the copy was made.
  Future<bool> _export() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (await widget.files.save('antrenamente-aikido.json', widget.store.exportBackup())) {
        _say(messenger, 'Copia a fost salvată');
        return true;
      }
    } catch (_) {
      _say(messenger, 'Salvarea a eșuat');
    }
    return false;
  }

  Future<void> _restore() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final text = await widget.files.pick();
      if (text == null || !mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restaurezi copia?'),
          content: const Text('Toate datele din aplicație vor fi înlocuite cu cele din fișier.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Renunță')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Înlocuiește')),
          ],
        ),
      );
      if (confirmed != true) return;
      await widget.store.importBackup(text);
      _say(messenger, 'Datele au fost restaurate');
    } catch (_) {
      _say(messenger, 'Fișierul nu este o copie validă');
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget button(String label, VoidCallback onPressed) => OutlinedButton(onPressed: onPressed, child: Text(label));

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text('Setări', style: text.headlineMedium),
          Text('Sporturi', style: text.titleMedium),
          for (final activity in widget.store.activities.value) _sport(activity),
          button('Adaugă sport', () => showProgramDialog(context, widget.store, widget.today)),
          Text('Întrebările', style: text.titleMedium),
          const Text(
            'După fiecare antrenament te întreb cum a fost. La ora de mai jos întreb din nou despre '
            'zilele rămase fără răspuns (și despre evenimentele din zilele fără antrenament).',
          ),
          button('Ora: ${widget.store.reminderTime}', _pickTime),
          if (widget.requestCalendar != null) ...[
            Text('Evenimente din calendar', style: text.titleMedium),
            const Text(
              'În zilele de antrenament, cu o oră înainte de început, aplicația se uită în calendarul '
              'telefonului (inclusiv Google Calendar). Dacă ai un eveniment în timpul antrenamentului, '
              'te întreabă dacă mai mergi. Calendarul doar se citește, pe telefon.',
            ),
            button(
              widget.store.calendarCheck ? 'Oprește verificarea calendarului' : 'Pornește verificarea calendarului',
              _toggleCalendar,
            ),
          ],
          if (widget.autoBackup != null) ...[
            Text('Copie automată', style: text.titleMedium),
            if (widget.store.backupStatus.value.uri == null) ...[
              const Text(
                'O dată pe săptămână, aplicația actualizează singură un fișier. '
                'Alege Google Drive când se deschide selectorul.',
              ),
              button('Pornește copia automată', _startAutoBackup),
            ] else ...[
              Text(_backupText(widget.store.backupStatus.value)),
              button('Oprește copia automată', widget.autoBackup!.stop),
            ],
          ],
          Text('Copie manuală', style: text.titleMedium),
          const Text('Datele stau pe telefon. O copie te ajută să le recuperezi dacă schimbi telefonul.'),
          button('Salvează o copie', _export),
          button('Restaurează dintr-o copie', _restore),
        ],
      ),
    );
  }
}
