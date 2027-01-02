// Port of the Kotlin app's reminder/Reminders.kt.
//
// Android runs Dart code when an alarm fires, so it behaves like the Kotlin app: the question and
// the calendar check are worked out at that moment. iOS doesn't let an app run at a set time, so
// there the notifications for the coming weeks are prepared in advance, whenever the data changes
// or the app is opened.
import 'dart:io';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:phone/phone.dart';
import 'package:timezone/timezone.dart' as tz;

import '../data/store.dart';
import '../domain/schedule.dart';
import 'planning.dart';

/// What the screens need from the reminders.
abstract interface class Reminders {
  /// Arms the next daily question and calendar check.
  Future<void> schedule();

  /// After the data changed in the app: the notifications follow.
  Future<void> syncActive();
}

/// For tests, and for platforms without notifications.
class NoReminders implements Reminders {
  const NoReminders();

  @override
  Future<void> schedule() async {}

  @override
  Future<void> syncActive() async {}
}

/// The port by which the background isolates tell the open app that they changed the database.
const storeChangedPort = 'store-changed';

const _plannedIds = 100;

/// iOS keeps at most 64 pending notifications per app.
const _plannedLimit = 60;

const _refreshAlarm = 1;
const _questionAlarm = 3;
const _conflictAlarm = 2;

const _title = 'Tracker antrenamente';
const _questionCategory = 'question';
const _conflictCategory = 'conflict';

const _present = 'present';
const _absent = 'absent';
const _go = 'go';
const _skip = 'skip';

/// The action of an overlap notification's button, followed by the sport's id. iOS needs its button
/// titles up front, so there the notification only opens the app.
const _pick = 'pick:';
const _overlapCategory = 'overlap';

final _plugin = FlutterLocalNotificationsPlugin();

Future<void> _initializePlugin() async {
  await _plugin.initialize(
    settings: InitializationSettings(
      android: const AndroidInitializationSettings('ic_notification'),
      iOS: DarwinInitializationSettings(
        notificationCategories: [
          DarwinNotificationCategory(_questionCategory, actions: [
            DarwinNotificationAction.plain(_present, 'Am fost'),
            DarwinNotificationAction.plain(_absent, 'N-am fost'),
          ]),
          DarwinNotificationCategory(_conflictCategory, actions: [
            DarwinNotificationAction.plain(_go, 'Merg'),
            DarwinNotificationAction.plain(_skip, 'Nu merg'),
          ]),
        ],
      ),
    ),
    onDidReceiveNotificationResponse: onNotificationAnswer,
    onDidReceiveBackgroundNotificationResponse: onNotificationAnswer,
  );
}

/// A store with what is on disk now; a background isolate may have been alive for days.
Future<Store> _background() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await _initializePlugin();
  final store = await Store.instance;
  await store.reload();
  return store;
}

@pragma('vm:entry-point')
Future<void> onNotificationAnswer(NotificationResponse response) async {
  final action = response.actionId;
  final payload = response.payload;
  if (action == null || payload == null) return;
  final store = await _background();
  final reminders = PhoneReminders(store);
  if (action.startsWith(_pick)) {
    await store.chooseSport(int.parse(action.substring(_pick.length)), LocalDate.parse(payload));
    await _plugin.cancel(id: response.id!);
    await reminders.syncActive();
    IsolateNameServer.lookupPortByName(storeChangedPort)?.send(null);
    return;
  }
  final (activity, date) = parsePayload(payload);
  // The sport may have been deleted since.
  if (store.activity(activity) == null) return;
  if (action == _go || action == _skip) {
    await store.answerConflict(activity, date, going: action == _go);
    await _plugin.cancel(id: response.id ?? conflictId(activity));
    await reminders.syncActive();
  } else if (action == _present || action == _absent) {
    await store.setStatus(activity, date, action == _present ? Status.present : Status.absent);
    await (Platform.isAndroid ? reminders._showNext(only: activity) : reminders.syncActive());
  }
  IsolateNameServer.lookupPortByName(storeChangedPort)?.send(null);
}

/// What a ringing alarm runs, on Android; [args] holds its id. Found by name, so keep it here.
@pragma('vm:entry-point')
Future<void> onAlarm(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  try {
    final reminders = PhoneReminders(await _background());
    switch (int.parse(args.single)) {
      case _questionAlarm:
        await reminders._showNext();
        await reminders.schedule();
      case _conflictAlarm:
        await reminders._checkConflicts();
        await reminders.schedule();
      // A question about today says "azi"; if it is still unanswered after midnight, it is
      // re-posted with its date instead.
      case _refreshAlarm:
        await reminders.syncActive();
    }
  } finally {
    await const Phone().alarmDone();
  }
}

/// Events on [day], from the phone's calendars.
Future<List<CalendarEvent>> deviceCalendarEvents(LocalDate day) async {
  const midnight = LocalTime(0, 0);
  final events = await const Phone().calendarEvents(day.atTime(midnight), day.plusDays(1).atTime(midnight));
  return [
    for (final e in events)
      CalendarEvent(e.title == null || e.title!.trim().isEmpty ? 'un eveniment' : e.title!, e.start, e.end),
  ];
}

class PhoneReminders implements Reminders {
  final Store store;

  PhoneReminders(this.store);

  /// Once, when the app starts: sets up the plugins, arms the alarms and asks to show
  /// notifications. The alarms come first, so they don't wait for the user's answer.
  Future<void> start() async {
    await _initializePlugin();
    if (Platform.isAndroid) {
      await schedule();
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } else {
      await _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, sound: true);
      await schedule();
    }
  }

  @override
  Future<void> schedule() async {
    if (!Platform.isAndroid) return _plan();
    // Arming the next alarm replaces one that is late, so what it had to show goes out now.
    final now = DateTime.now();
    if (missedQuestion(now, store.reminderTime, store.activities.value, store.askedAt)) await _showNext();
    await _arm(_questionAlarm, nextQuestionTime(now, store.reminderTime, store.activities.value));
    final checks = [
      if (store.calendarCheck) ?nextConflictCheck(now, store.activities.value),
      ?nextOverlapCheck(now, store.activities.value),
    ]..sort();
    final check = checks.firstOrNull;
    if (check != null) {
      await _arm(_conflictAlarm, check);
    } else {
      await const Phone().cancelAlarm(_conflictAlarm);
    }
  }

  @override
  Future<void> syncActive() async {
    if (!Platform.isAndroid) return _plan();
    final today = LocalDate.fromDateTime(DateTime.now());
    final overlapping = {
      for (final group in Schedule.openOverlaps(store.activities.value, DateTime.now())) overlapId(group),
    };
    for (final shown in await _plugin.getActiveNotifications()) {
      final id = shown.id;
      if (id == null) continue;
      if (isOverlapId(id)) {
        if (!overlapping.contains(id)) await _plugin.cancel(id: id);
      } else if (questionActivity(id) case final sport?) {
        final activity = store.activity(sport);
        if (activity == null) {
          await _plugin.cancel(id: id);
        } else {
          await _showQuestion(activity, alert: false);
        }
      } else if (conflictActivity(id) case final sport?) {
        final activity = store.activity(sport);
        if (!store.calendarCheck ||
            activity == null ||
            activity.archived ||
            activity.conflictAnsweredOn == today ||
            !Schedule.checksCalendar(activity.entries, today, activity.program)) {
          await _plugin.cancel(id: id);
        }
      }
    }
  }

  // Re-arming an id replaces the previous alarm.
  Future<void> _arm(int id, DateTime at) =>
      const Phone().setAlarm(id, at, library: 'package:antrenamente/reminder/reminders.dart', function: 'onAlarm');

  /// Asks the oldest open question of each sport, or of [only] that one. A notification rings when
  /// there is news; otherwise one already on screen is just brought up to date.
  Future<void> _showNext({int? only}) async {
    final now = DateTime.now();
    final since = store.askedAt;
    final shown = {for (final n in await _plugin.getActiveNotifications()) n.id};
    for (final activity in store.activities.value) {
      if (only != null) {
        if (activity.id == only) await _showQuestion(activity, alert: true);
      } else if (newsSince(activity, since, now, store.reminderTime)) {
        await _showQuestion(activity, alert: true);
      } else if (shown.contains(questionId(activity.id))) {
        await _showQuestion(activity, alert: false);
      }
    }
    if (only == null) await store.setAskedAt(now);
  }

  /// The oldest open question of [activity], or nothing when none is due.
  Future<void> _showQuestion(Activity activity, {required bool alert}) async {
    final now = DateTime.now();
    final id = questionId(activity.id);
    final due = Schedule.dueFor(activity, now, store.reminderTime);
    if (due.isEmpty) return _plugin.cancel(id: id);
    final question = due.first;
    final today = LocalDate.fromDateTime(now);
    if (question.date == today) {
      await _arm(_refreshAlarm, today.plusDays(1).atTime(const LocalTime(0, 1)));
    }
    final text = question.text(today, sport: sportName(activity, store.activities.value));
    await _plugin.show(
      id: id,
      title: _title,
      body: text,
      notificationDetails:
          _details(text, _questionCategory, const {_present: 'Am fost', _absent: 'N-am fost'}, alert: alert),
      payload: payloadFor(activity.id, question.date),
    );
  }

  /// Asks which sport the user goes to when two overlap and, for each sport whose check time has
  /// come, whether they still go when the calendar has a clashing event.
  Future<void> _checkConflicts() async {
    final now = DateTime.now();
    final today = LocalDate.fromDateTime(now);
    final last = store.conflictCheckedAt;
    final since = last == null || last.isAfter(now) ? null : last;
    // Not its time yet, or already checked by an earlier alarm.
    bool waits(DateTime at) => at.isAfter(now) || (since != null && !at.isAfter(since));

    final overlaps = Schedule.openOverlaps(store.activities.value, now);
    for (final group in overlaps) {
      if (waits(overlapTime(group, today))) continue;
      final text = Schedule.overlapQuestion(group, today);
      await _plugin.show(
        id: overlapId(group),
        title: _title,
        body: text,
        // Android shows three buttons; the card in the app has them all.
        notificationDetails:
            _details(text, _overlapCategory, {for (final a in group.take(3)) '$_pick${a.id}': a.name}),
        payload: today.toString(),
      );
    }

    final events = store.calendarCheck ? await deviceCalendarEvents(today) : const <CalendarEvent>[];
    // A sport waiting to be chosen between isn't asked about twice.
    final asked = {for (final group in overlaps) for (final a in group) a.id};
    for (final activity in store.activities.value) {
      final slot = activity.program.slotOn(today);
      if (!store.calendarCheck || activity.archived || slot == null || asked.contains(activity.id)) continue;
      if (waits(today.atTime(Schedule.conflictCheckTime(slot)))) continue;
      // A late alarm is useless once training has started, which this also covers.
      final text = Schedule.conflictToAsk(
          activity.entries, events, now, activity.program, activity.conflictAnsweredOn,
          sport: sportName(activity, store.activities.value));
      if (text == null) continue;
      await _plugin.show(
        id: conflictId(activity.id),
        title: _title,
        body: text,
        notificationDetails: _details(text, _conflictCategory, const {_go: 'Merg', _skip: 'Nu merg'}),
        payload: payloadFor(activity.id, today),
      );
    }
    await store.setConflictCheckedAt(now);
  }

  static Future<void> _planning = Future.value();

  /// One plan at a time: two changes in a row (a restored copy) must not mix their notifications.
  Future<void> _plan() => _planning = _planning.then((_) => _planNow(), onError: (_) => _planNow());

  /// iOS: replaces every notification with those for the coming weeks, as things stand now.
  Future<void> _planNow() async {
    await _plugin.cancelAll();
    final now = DateTime.now();
    final activities = store.activities.value;
    final planned = [
      for (final p in _plannedOverlaps(activities, now)) (p, _overlapCategory),
      for (final p in plannedQuestions(activities, now, store.reminderTime)) (p, _questionCategory),
      if (store.calendarCheck)
        for (final p in await _plannedConflicts(activities, now)) (p, _conflictCategory),
    ]..sort((a, b) => a.$1.at.compareTo(b.$1.at));
    for (final (i, (notification, category)) in planned.take(_plannedLimit).indexed) {
      await _planOne(_plannedIds + i, notification, category);
    }
  }

  List<Planned> _plannedOverlaps(List<Activity> activities, DateTime now) {
    final planned = <Planned>[];
    var day = LocalDate.fromDateTime(now);
    for (var i = 0; i < 14; i++, day = day.plusDays(1)) {
      for (final group in Schedule.overlaps(activities, day)) {
        final at = overlapTime(group, day);
        if (at.isAfter(now)) planned.add(Planned(at, group.first.id, day, Schedule.overlapQuestion(group, day)));
      }
    }
    return planned;
  }

  Future<List<Planned>> _plannedConflicts(List<Activity> activities, DateTime now) async {
    final events = <LocalDate, List<CalendarEvent>>{};
    final planned = <Planned>[];
    for (final activity in activities) {
      if (activity.archived) continue;
      for (final day in plannedCheckDays(activity, now)) {
        if (day == activity.conflictAnsweredOn ||
            Schedule.overlaps(activities, day).any((g) => g.any((a) => a.id == activity.id))) {
          continue;
        }
        final slot = activity.program.slotOn(day)!;
        final conflicts = Schedule.conflicts(events[day] ??= await deviceCalendarEvents(day), day, slot);
        if (conflicts.isEmpty) continue;
        final at = day.atTime(Schedule.conflictCheckTime(slot));
        final text = Schedule.conflictQuestion(conflicts, day, sport: sportName(activity, activities));
        planned.add(Planned(at, activity.id, day, text));
      }
    }
    return planned;
  }

  Future<void> _planOne(int id, Planned planned, String category) => _plugin.zonedSchedule(
        id: id,
        title: _title,
        body: planned.text,
        // An absolute moment, so UTC serves as well as the phone's zone.
        scheduledDate: tz.TZDateTime.from(planned.at, tz.UTC),
        notificationDetails: NotificationDetails(iOS: DarwinNotificationDetails(categoryIdentifier: category)),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: payloadFor(planned.activity, planned.date),
      );

  NotificationDetails _details(String text, String category, Map<String, String> actions, {bool alert = true}) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          'questions',
          'Întrebări despre antrenamente',
          importance: Importance.high,
          priority: Priority.high,
          onlyAlertOnce: !alert,
          category: AndroidNotificationCategory.reminder,
          styleInformation: BigTextStyleInformation(text),
          actions: [for (final MapEntry(:key, :value) in actions.entries) AndroidNotificationAction(key, value)],
        ),
        iOS: DarwinNotificationDetails(categoryIdentifier: category),
      );
}
