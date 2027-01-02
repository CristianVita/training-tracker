// Colors from the Kotlin app's ui/AikidoApp.kt.
import 'package:flutter/material.dart';

const presentColor = Color(0xFF2E9E5B);
const absentColor = Color(0xFFD64545);
const notHeldColor = Color(0xFF7A7F8C);
const examColor = Color(0xFFF2B01E);
const onExamColor = Color(0xFF1F2A44);
const vacationColor = Color(0xFF3B82C4);

const _navy = Color(0xFF1F2A44);

ThemeData appTheme(Brightness brightness) {
  final base = ColorScheme.fromSeed(seedColor: _navy, brightness: brightness);
  final scheme = brightness == Brightness.light
      ? base.copyWith(
          primary: _navy,
          onPrimary: Colors.white,
          secondaryContainer: const Color(0xFFDDE3F3),
          surface: const Color(0xFFFAFAFC),
        )
      : base.copyWith(primary: const Color(0xFFB9C6EA), onPrimary: _navy);
  return ThemeData(colorScheme: scheme);
}
