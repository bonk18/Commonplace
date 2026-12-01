import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:synchronized/synchronized.dart';
import 'package:timezone/data/latest_all.dart' as timezone_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/todo_item.dart';
import 'app_database.dart';

/// Android-only local reminders; SQLite is the source of truth.
class ReminderService {
  ReminderService._();
  static final instance = ReminderService._();
  final _notifications = FlutterLocalNotificationsPlugin();
  final _lock = Lock();
  Future<void>? _initializing;

  Future<void> _initialize() =>
      _initializing ??= _setup().catchError((Object error) {
        _initializing = null;
        throw error;
      });

  Future<void> _setup() async {
    timezone_data.initializeTimeZones();
    await _refreshTimezone();
    await _notifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
  }

  Future<void> _refreshTimezone() async {
    final info = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(info.identifier));
  }

  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _lock.synchronized(() async {
        await _initialize();
        final android = _notifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (android == null) return false;
        if (await android.requestNotificationsPermission() != true) {
          return false;
        }
        if (await android.canScheduleExactNotifications() == true) return true;
        return await android.requestExactAlarmsPermission() == true;
      });
    } catch (error) {
      debugPrint('Cannot request reminder permission: $error');
      return false;
    }
  }

  /// A one-time reminder cannot fire if all chosen alarms are already past.
  static bool hasFutureAlarm(
    DateTime date,
    String time,
    Iterable<int> offsets, {
    DateTime? now,
  }) {
    final start = DateTime(
      date.year,
      date.month,
      date.day,
      int.parse(time.substring(0, 2)),
      int.parse(time.substring(3, 5)),
    );
    final current = now ?? DateTime.now();
    final alarms = offsets.isEmpty ? const [0] : offsets;
    return alarms.any(
      (minutes) => start.subtract(Duration(minutes: minutes)).isAfter(current),
    );
  }

  bool _occurs(TodoItem item, DateTime date) {
    final start = item.scheduledDate!;
    final days = DateTime.utc(
      date.year,
      date.month,
      date.day,
    ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
    if (days < 0 ||
        (item.recurrenceUntil != null &&
            date.isAfter(
              DateTime(
                item.recurrenceUntil!.year,
                item.recurrenceUntil!.month,
                item.recurrenceUntil!.day,
              ),
            ))) {
      return false;
    }
    return switch (item.recurrenceRule) {
      'daily' => true,
      'weekly' => days % 7 == 0,
      'monthly' => date.day == start.day,
      'yearly' => date.month == start.month && date.day == start.day,
      _ => days == 0,
    };
  }

  /// Refreshes a bounded set of one-time alarms, allowing exceptions and
  /// multiple offsets to suppress/change a single occurrence correctly.
  Future<void> reconcile() async {
    if (!Platform.isAndroid) return;
    try {
      await _lock.synchronized(() async {
        await _initialize();
        await _refreshTimezone();
        final db = await AppDatabase.instance.database;
        final rows = await db.query(
          'todo_items',
          where: 'is_completed = 0 AND scheduled_date IS NOT NULL',
        );
        final exceptions = {
          for (final row in await db.query('calendar_occurrence_overrides'))
            '${row['series_id']}|${row['occurrence_date']}': row,
        };
        final now = tz.TZDateTime.now(tz.local);
        await _notifications.cancelAllPendingNotifications();
        var nextId = 1;
        for (var i = 0; i <= 366 && nextId <= 400; i++) {
          final date = DateTime(now.year, now.month, now.day + i);
          for (final row in rows) {
            final item = TodoItem.fromMap(row);
            if (!_occurs(item, date)) continue;
            final override =
                exceptions['${item.id}|${AppDatabase.dateKey(date)}'];
            if (override?['is_deleted'] == 1) continue;
            final time =
                item.reminderTime ??
                (override != null
                    ? override['event_start_time'] as String?
                    : item.eventStartTime);
            if (time == null) continue;
            final offsets = override?['reminder_offsets'] == null
                ? item.reminderOffsets
                : (jsonDecode(override!['reminder_offsets'] as String) as List)
                      .cast<int>();
            if (offsets.isEmpty && item.reminderTime == null) continue;
            for (final offset in offsets.isEmpty ? const [0] : offsets) {
              final when = tz.TZDateTime(
                tz.local,
                date.year,
                date.month,
                date.day,
                int.parse(time.substring(0, 2)),
                int.parse(time.substring(3, 5)),
              ).subtract(Duration(minutes: offset));
              if (!when.isAfter(now) || nextId > 400) continue;
              try {
                await _notifications.zonedSchedule(
                  id: nextId++,
                  title: override?['title'] as String? ?? item.title,
                  body: override?['description'] as String? ?? item.description,
                  scheduledDate: when,
                  notificationDetails: const NotificationDetails(
                    android: AndroidNotificationDetails(
                      'dated_reminders',
                      'Dated reminders',
                      channelDescription: 'Calendar and To-Do reminders',
                      importance: Importance.high,
                      priority: Priority.high,
                    ),
                  ),
                  androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
                );
              } catch (error) {
                debugPrint('Could not schedule reminder: $error');
              }
            }
          }
        }
      });
    } catch (error) {
      debugPrint('Could not refresh reminders: $error');
    }
  }
}
