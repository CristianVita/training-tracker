import 'dart:convert';

import 'package:file_picker/file_picker.dart';

/// The system's file chooser, behind an interface so tests can do without it.
abstract interface class BackupFiles {
  /// Saves [text] in a file the user chooses. False if they cancelled; throws if writing failed.
  Future<bool> save(String name, String text);

  /// The text of a file the user chooses, or null if they cancelled. Throws if it can't be read.
  Future<String?> pick();
}

class PickerBackupFiles implements BackupFiles {
  const PickerBackupFiles();

  @override
  Future<bool> save(String name, String text) async =>
      await FilePicker.saveFile(fileName: name, bytes: utf8.encode(text), mimeType: 'application/json') != null;

  @override
  Future<String?> pick() async {
    // Not filtered by type: Drive may not report a backup as JSON. Invalid files are rejected on read.
    final file = await FilePicker.pickFile();
    return file == null ? null : utf8.decode(await file.readAsBytes());
  }
}
