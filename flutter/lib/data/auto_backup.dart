// Port of the Kotlin app's data/AutoBackup.kt: once a week, a user-chosen file (typically on Google
// Drive) is overwritten with the current data, in the same format as a manual backup. Android only.
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:phone/phone.dart';
import 'package:workmanager/workmanager.dart';

import '../reminder/reminders.dart' show storeChangedPort;
import 'store.dart';

/// What the settings screen needs to turn the weekly copy on and off.
abstract interface class AutoBackup {
  /// Lets the user pick the file. False if they cancelled; throws if the place can't be kept.
  Future<bool> start();

  Future<void> stop();
}

const _workName = 'auto-backup-weekly';

@pragma('vm:entry-point')
void backupDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    final store = await Store.instance;
    await store.reload();
    final uri = store.backupStatus.value.uri;
    if (uri == null) return true;
    var saved = true;
    try {
      await const Phone().writeFile(uri, store.exportBackup());
    } catch (_) {
      saved = false;
    }
    await store.recordBackupResult(saved);
    IsolateNameServer.lookupPortByName(storeChangedPort)?.send(null);
    // False asks WorkManager to try again.
    return saved;
  });
}

class WeeklyBackup implements AutoBackup {
  final Store store;

  WeeklyBackup(this.store);

  static Future<void> initialize() => Workmanager().initialize(backupDispatcher);

  @override
  Future<bool> start() async {
    final uri = await const Phone().createBackupFile('antrenamente-aikido-auto.json');
    if (uri == null) return false;
    await store.setBackupTarget(uri);
    // The first copy runs as soon as there is a network.
    await Workmanager().registerPeriodicTask(
      _workName,
      _workName,
      frequency: const Duration(days: 7),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
    );
    return true;
  }

  @override
  Future<void> stop() async {
    await Workmanager().cancelByUniqueName(_workName);
    final uri = store.backupStatus.value.uri;
    if (uri != null) await const Phone().releaseFile(uri);
    await store.setBackupTarget(null);
  }
}
