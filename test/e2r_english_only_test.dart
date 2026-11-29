// E2r (0.12.2): the app is English only again (owner's request). Hindi and
// Kannada were removed. A language saved by 0.12.1 must load without error
// and be ignored.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isekaidrop/settings/settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'E2r: a 0.12.1 language setting loads without error and is dropped',
    () async {
      SharedPreferences.setMockInitialValues({
        'settings_schema_version': 4,
        'language': 'kn',
        'theme_mode': 'dark',
      });
      final s = await SettingsController.load();
      final prefs = await SharedPreferences.getInstance();
      expect(SettingsController.schemaVersion, 5);
      expect(prefs.getInt('settings_schema_version'), 5);
      expect(prefs.containsKey('language'), isFalse);
      expect(s.themeMode, ThemeMode.dark); // other settings kept
      // Loading again is fine (migration is safe to repeat).
      await SettingsController.load();
      expect(prefs.getInt('settings_schema_version'), 5);
    },
  );

  test('E2r: a broken language value (not a string) also loads', () async {
    SharedPreferences.setMockInitialValues({
      'settings_schema_version': 4,
      'language': 7,
    });
    await SettingsController.load();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('language'), isFalse);
  });

  test(
    'E2r: older installs (schema 3) go straight to 5 without a language',
    () async {
      SharedPreferences.setMockInitialValues({'settings_schema_version': 3});
      await SettingsController.load();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('settings_schema_version'), 5);
      expect(prefs.containsKey('language'), isFalse);
    },
  );

  test('E2r: no Hindi/Kannada files, no language packages, no picker', () {
    expect(Directory('lib/l10n').existsSync(), isFalse);
    expect(File('l10n.yaml').existsSync(), isFalse);
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(contains('flutter_localizations')));
    expect(pubspec, isNot(contains('intl:')));
    expect(
      RegExp(r'^  generate: true', multiLine: true).hasMatch(pubspec),
      isFalse,
    );
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      final src = f.readAsStringSync();
      expect(src, isNot(contains('settings-language')), reason: f.path);
      expect(src, isNot(contains('हिन्दी')), reason: f.path);
      expect(src, isNot(contains('ಕನ್ನಡ')), reason: f.path);
    }
  });
}
