enum HabitFrequency { daily, weekly, monthly, custom }

enum HabitDayStatus { complete, incomplete, skipped }

class Habit {
  const Habit({
    required this.id,
    required this.uuid,
    required this.updatedAt,
    required this.name,
    required this.frequency,
    required this.frequencyValue,
    required this.createdAt,
  });

  final int id;
  final String uuid;
  final DateTime updatedAt;
  final String name;
  final HabitFrequency frequency;
  final int frequencyValue;
  final DateTime createdAt;

  factory Habit.fromMap(Map<String, Object?> map) => Habit(
    id: map['id'] as int,
    uuid: map['uuid'] as String,
    updatedAt: DateTime.parse(map['updated_at'] as String),
    name: map['name'] as String,
    frequency: HabitFrequency.values.firstWhere(
      (value) => value.name == map['frequency'] as String,
      orElse: () => HabitFrequency.daily,
    ),
    frequencyValue: map['frequency_value'] as int? ?? 1,
    createdAt: DateTime.parse(map['created_at'] as String),
  );
}
