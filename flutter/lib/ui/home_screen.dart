// Port of the Kotlin app's ui/HomeScreen.kt.
import 'package:flutter/material.dart';

import '../data/store.dart';
import '../domain/schedule.dart';
import '../reminder/planning.dart';
import 'theme.dart';

class HomeScreen extends StatelessWidget {
  final Store store;
  final DateTime now;

  /// Today's "are you still going?" questions that wait for an answer, by sport.
  final List<(int, String)> conflicts;
  final void Function(int activity, bool going) onConflictAnswer;

  /// Today's trainings that overlap and wait for a choice.
  final List<List<Activity>> overlaps;
  final void Function(int activity) onChooseSport;
  final void Function(int activity) onCancelTraining;

  const HomeScreen({
    super.key,
    required this.store,
    required this.now,
    this.conflicts = const [],
    required this.onConflictAnswer,
    this.overlaps = const [],
    required this.onChooseSport,
    required this.onCancelTraining,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final activities = store.activities.value;
    final active = activities.where((a) => !a.archived).toList();
    final today = LocalDate.fromDateTime(now);
    String? name(Activity a) => sportName(a, activities);

    final due = [
      for (final a in active)
        for (final q in Schedule.dueFor(a, now, store.reminderTime)) (a, q),
    ]..sort((x, y) => x.$2.date.compareTo(y.$2.date));
    // Today's sessions, while it is still too early to ask about them.
    final laterToday = [
      for (final a in active)
        for (final q in Schedule.pending(a.entries, a.trackingStart, today, a.program))
          if (q.date == today && !due.contains((a, q))) (a, q),
    ]..sort((x, y) => Schedule.questionTimeOn(today, store.reminderTime, x.$1.program)
        .compareTo(Schedule.questionTimeOn(today, store.reminderTime, y.$1.program)));
    final next = [
      for (final a in active)
        if (Schedule.nextTraining(a.entries, today, a.program) case final date?) (a, date),
    ]..sort((x, y) => x.$2.compareTo(y.$2));
    final upcoming = [
      for (final a in active)
        for (final event in Schedule.upcomingEvents(a.entries, today)) (a, event),
    ]..sort((x, y) => x.$2.date.compareTo(y.$2.date));

    String laterTitle(Activity a, Question q) {
      if (q.title == null) return 'Azi ai ${name(a) ?? 'antrenament'}';
      return name(a) == null ? 'Azi: ${q.title}' : 'Azi: ${q.title} (${a.name})';
    }

    String upToDate() {
      if (next.isEmpty) return active.isEmpty ? 'Niciun sport activ. Poți relua unul din Setări.' : '';
      final (a, date) = next.first;
      final sport = name(a);
      return 'Următorul antrenament: ${sport == null ? '' : '$sport, '}${formatDay(date)}';
    }

    return ListView(
      // The bottom space keeps the last rows clear of the add button.
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      children: [
        Text('Tracker antrenamente', style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 16),
        if (store.backupStatus.value.failed) ...[
          const Text('Copia automată nu s-a salvat. Verifică în Setări.', style: TextStyle(color: absentColor)),
          const SizedBox(height: 16),
        ],
        for (final group in overlaps) ...[
          _OverlapCard(group: group, today: today, onChoose: onChooseSport, onCancel: onCancelTraining),
          const SizedBox(height: 16),
        ],
        for (final (activity, question) in conflicts) ...[
          _ConflictCard(
            key: ValueKey('conflict-$activity'),
            text: question,
            onAnswer: (going) => onConflictAnswer(activity, going),
          ),
          const SizedBox(height: 16),
        ],
        for (final (a, question) in due) ...[
          _QuestionCard(
            key: ValueKey((a.id, question.date)),
            question: question,
            sport: name(a),
            today: today,
            onAnswer: (status) => store.setStatus(a.id, question.date, status),
          ),
          const SizedBox(height: 16),
        ],
        for (final (a, question) in laterToday) ...[
          _InfoCard(
            title: laterTitle(a, question),
            body: 'Te întreb cum a fost după ora ${Schedule.questionTimeOn(today, store.reminderTime, a.program)}.',
          ),
          const SizedBox(height: 16),
        ],
        if (laterToday.isEmpty && due.isEmpty) ...[
          _InfoCard(title: 'Ești la zi', body: upToDate()),
          const SizedBox(height: 16),
        ],
        for (final (i, a) in active.indexed) ...[
          if (name(a) != null) ...[
            if (i > 0) const SizedBox(height: 16),
            Text(a.name, style: text.titleMedium),
            const SizedBox(height: 8),
          ],
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Expanded(
                  child: _StatCard(
                    'Luna asta',
                    Schedule.monthStats(a.entries, YearMonth(today.year, today.month), a.program, since: a.since),
                  ),
                ),
                Expanded(
                  child: _StatCard(
                    'În ${today.year}',
                    Schedule.yearStats(a.entries, today.year, a.program, since: a.since),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (upcoming.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Urmează', style: text.titleMedium),
          for (final (a, event) in upcoming) ...[
            const SizedBox(height: 16),
            Text(event.title ?? '', style: const TextStyle(fontWeight: FontWeight.w500)),
            Text('${formatDay(event.date)}${name(a) == null ? '' : ' · ${a.name}'}', style: text.bodySmall),
          ],
        ],
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  final String title;
  final String body;

  const _InfoCard({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [Text(title, style: Theme.of(context).textTheme.titleMedium), Text(body)],
        ),
      ),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  final Question question;
  final String? sport;
  final LocalDate today;
  final ValueChanged<Status> onAnswer;

  const _QuestionCard({super.key, required this.question, this.sport, required this.today, required this.onAnswer});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget answer(String label, Color color, Status status) => Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
            onPressed: () => onAnswer(status),
            child: Text(label),
          ),
        );

    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (question.date == today.plusDays(-1)) ...[
              Text('Ieri', style: text.labelLarge),
              const SizedBox(height: 12),
            ],
            Text(question.text(today, sport: sport), style: text.titleMedium),
            const SizedBox(height: 12),
            Row(
              spacing: 8,
              children: [
                answer('Am fost', presentColor, Status.present),
                answer('N-am fost', absentColor, Status.absent),
              ],
            ),
            const SizedBox(height: 8),
            Center(child: TextButton(onPressed: () => onAnswer(Status.notHeld), child: const Text('Nu s-a ținut'))),
          ],
        ),
      ),
    );
  }
}

class _OverlapCard extends StatelessWidget {
  final List<Activity> group;
  final LocalDate today;
  final ValueChanged<int> onChoose;
  final ValueChanged<int> onCancel;

  const _OverlapCard({required this.group, required this.today, required this.onChoose, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(Schedule.overlapQuestion(group, today), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in group) FilledButton(onPressed: () => onChoose(a.id), child: Text(a.name)),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final a in group)
                  TextButton(onPressed: () => onCancel(a.id), child: Text('${a.name} nu se ține')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ConflictCard extends StatelessWidget {
  final String text;
  final ValueChanged<bool> onAnswer;

  const _ConflictCard({super.key, required this.text, required this.onAnswer});

  @override
  Widget build(BuildContext context) {
    Widget answer(String label, Color color, bool going) => Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
            onPressed: () => onAnswer(going),
            child: Text(label),
          ),
        );

    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(text, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(spacing: 8, children: [answer('Merg', presentColor, true), answer('Nu merg', absentColor, false)]),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final Stats stats;

  const _StatCard(this.label, this.stats);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: text.labelLarge),
            Text('${stats.percent}%', style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
            Text('${stats.present} din ${trainingCount(stats.scheduled)}', style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}
