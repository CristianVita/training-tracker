import 'dart:io';

import 'package:flutter/material.dart';
import 'package:phone/phone.dart';

import 'data/auto_backup.dart';
import 'data/store.dart';
import 'reminder/reminders.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await Store.instance;
  final reminders = PhoneReminders(store);
  if (Platform.isAndroid) await WeeklyBackup.initialize();
  runApp(AikidoApp(
    store: store,
    reminders: reminders,
    autoBackup: Platform.isAndroid ? WeeklyBackup(store) : null,
    requestCalendar: const Phone().requestCalendarPermission,
    calendarEvents: deviceCalendarEvents,
  ));
  // After the first frame, so the permission question appears over the app.
  await reminders.start();
}
