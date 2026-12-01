import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'app_database.dart';

/// Device-local tour state. A fresh database opts in; existing databases do not.
class FirstRunTour {
  FirstRunTour._();
  static final instance = FirstRunTour._();
  final step = ValueNotifier<int?>(null);

  Future<void> load() async {
    final rows = await (await AppDatabase.instance.database).query(
      'app_settings',
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: ['onboarding_pending'],
      limit: 1,
    );
    step.value = rows.isNotEmpty && rows.single['setting_value'] == '1'
        ? 0
        : null;
  }

  void replay() => step.value = 0;

  Future<void> finish() async {
    await (await AppDatabase.instance.database).insert('app_settings', {
      'setting_key': 'onboarding_pending',
      'setting_value': '0',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    step.value = null;
  }
}
