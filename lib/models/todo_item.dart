import 'dart:convert';

class TodoItem {
  const TodoItem({
    this.id,
    this.uuid,
    this.createdAt,
    this.updatedAt,
    this.completedAt,
    this.sectionId,
    required this.title,
    required this.description,
    this.isCompleted = false,
    this.sourceType = TaskSource.todo,
    this.scheduledDate,
    this.reminderTime,
    this.reminderOffsets = const [],
    this.recurrenceRule = 'none',
    this.recurrenceUntil,
    this.location,
    this.eventStartTime,
    this.eventEndTime,
    this.occurrenceDate,
    this.isPermanent = false,
    this.expiresOn,
  });

  final int? id;
  final String? uuid;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// When this To-Do was marked complete; independent of its due date.
  final DateTime? completedAt;
  final int? sectionId;
  final String title;
  final String description;
  final bool isCompleted;
  final TaskSource sourceType;
  final DateTime? scheduledDate;

  /// Local wall-clock time (HH:mm); null means no notification.
  final String? reminderTime;

  /// Minutes before the chosen reminder time, or event start when none is set.
  final List<int> reminderOffsets;
  final String recurrenceRule;
  final DateTime? recurrenceUntil;
  final String? location;
  final String? eventStartTime;
  final String? eventEndTime;

  /// Date of the displayed occurrence for repeating calendar entries.
  final DateTime? occurrenceDate;
  final bool isPermanent;
  final DateTime? expiresOn;

  TodoItem copyWith({
    int? id,
    String? uuid,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? completedAt,
    int? sectionId,
    bool clearSection = false,
    String? title,
    String? description,
    bool? isCompleted,
    TaskSource? sourceType,
    DateTime? scheduledDate,
    bool clearScheduledDate = false,
    String? reminderTime,
    bool clearReminderTime = false,
    List<int>? reminderOffsets,
    String? recurrenceRule,
    DateTime? recurrenceUntil,
    bool clearRecurrenceUntil = false,
    String? location,
    bool clearLocation = false,
    String? eventStartTime,
    String? eventEndTime,
    DateTime? occurrenceDate,
    bool? isPermanent,
    DateTime? expiresOn,
    bool clearExpiresOn = false,
  }) {
    return TodoItem(
      id: id ?? this.id,
      uuid: uuid ?? this.uuid,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      completedAt: isCompleted == false
          ? null
          : (completedAt ?? this.completedAt),
      sectionId: clearSection ? null : (sectionId ?? this.sectionId),
      title: title ?? this.title,
      description: description ?? this.description,
      isCompleted: isCompleted ?? this.isCompleted,
      sourceType: sourceType ?? this.sourceType,
      scheduledDate: clearScheduledDate
          ? null
          : (scheduledDate ?? this.scheduledDate),
      reminderTime: clearReminderTime
          ? null
          : (reminderTime ?? this.reminderTime),
      reminderOffsets: reminderOffsets ?? this.reminderOffsets,
      recurrenceRule: recurrenceRule ?? this.recurrenceRule,
      recurrenceUntil: clearRecurrenceUntil
          ? null
          : (recurrenceUntil ?? this.recurrenceUntil),
      location: clearLocation ? null : (location ?? this.location),
      eventStartTime: eventStartTime ?? this.eventStartTime,
      eventEndTime: eventEndTime ?? this.eventEndTime,
      occurrenceDate: occurrenceDate ?? this.occurrenceDate,
      isPermanent: isPermanent ?? this.isPermanent,
      expiresOn: clearExpiresOn ? null : (expiresOn ?? this.expiresOn),
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      if (uuid != null) 'uuid': uuid,
      if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
      'section_id': sectionId,
      'title': title,
      'description': description,
      'is_completed': isCompleted ? 1 : 0,
      'completed_at': completedAt?.toUtc().toIso8601String(),
      'source_type': sourceType.name,
      'scheduled_date': _encodeDate(scheduledDate),
      'reminder_time': reminderTime,
      'reminder_offsets': jsonEncode(reminderOffsets),
      'recurrence_rule': recurrenceRule,
      'recurrence_until': _encodeDate(recurrenceUntil),
      'location': location,
      'event_start_time': eventStartTime,
      'event_end_time': eventEndTime,
      'is_permanent': isPermanent ? 1 : 0,
      'expires_on': _encodeDate(expiresOn),
    };
  }

  factory TodoItem.fromMap(Map<String, Object?> map) {
    return TodoItem(
      id: map['id'] as int?,
      uuid: map['uuid'] as String?,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? ''),
      updatedAt: DateTime.tryParse(map['updated_at'] as String? ?? ''),
      completedAt: DateTime.tryParse(map['completed_at'] as String? ?? ''),
      sectionId: map['section_id'] as int?,
      title: map['title'] as String,
      description: map['description'] as String,
      isCompleted: (map['is_completed'] as int? ?? 0) == 1,
      sourceType: TaskSourceX.fromDatabaseValue(
        map['source_type'] as String? ?? TaskSource.todo.name,
      ),
      scheduledDate: _decodeDate(map['scheduled_date'] as String?),
      reminderTime: map['reminder_time'] as String?,
      reminderOffsets:
          (jsonDecode(map['reminder_offsets'] as String? ?? '[]') as List)
              .cast<int>(),
      recurrenceRule: map['recurrence_rule'] as String? ?? 'none',
      recurrenceUntil: _decodeDate(map['recurrence_until'] as String?),
      location: map['location'] as String?,
      eventStartTime: map['event_start_time'] as String?,
      eventEndTime: map['event_end_time'] as String?,
      occurrenceDate: _decodeDate(map['occurrence_date'] as String?),
      isPermanent: (map['is_permanent'] as int? ?? 0) == 1,
      expiresOn: _decodeDate(map['expires_on'] as String?),
    );
  }

  bool get isCalendarEntry => sourceType == TaskSource.calendar;

  static String? _encodeDate(DateTime? date) {
    if (date == null) {
      return null;
    }

    return _dateOnly(date).toIso8601String().split('T').first;
  }

  static DateTime? _decodeDate(String? value) {
    if (value == null || value.isEmpty) {
      return null;
    }

    return DateTime.tryParse(value);
  }

  static DateTime _dateOnly(DateTime value) {
    return DateTime(value.year, value.month, value.day);
  }
}

enum TaskSource { todo, calendar }

extension TaskSourceX on TaskSource {
  static TaskSource fromDatabaseValue(String value) {
    return TaskSource.values.firstWhere(
      (source) => source.name == value,
      orElse: () => TaskSource.todo,
    );
  }
}
