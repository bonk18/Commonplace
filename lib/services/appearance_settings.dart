import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'app_database.dart';

/// Opacity of cards and navigation surfaces, not their text or symbols.
class AppearanceSettings {
  AppearanceSettings._();
  static final instance = AppearanceSettings._();
  static const defaultOpacity = 40;

  final opacityPercent = ValueNotifier<int>(defaultOpacity);

  Future<void> load() async {
    final rows = await (await AppDatabase.instance.database).query(
      'app_settings',
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: ['panel_opacity'],
      limit: 1,
    );
    final saved = rows.isEmpty
        ? null
        : int.tryParse(rows.single['setting_value'] as String);
    opacityPercent.value = saved != null && saved >= 0 && saved <= 100
        ? saved
        : defaultOpacity;
  }

  void preview(int percent) =>
      opacityPercent.value = percent.clamp(0, 100).toInt();

  Future<void> save(int percent) async {
    if (percent < 0 || percent > 100) throw ArgumentError('Invalid opacity');
    await (await AppDatabase.instance.database).insert('app_settings', {
      'setting_key': 'panel_opacity',
      'setting_value': '$percent',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    opacityPercent.value = percent;
  }
}
