import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:notification_app/services/plan_import.dart';

void main() {
  final importer = PlanImport(
    File('assets/plans/import_schema_v1.json').readAsStringSync(),
  );
  final simple = File('docs/examples/simple_plan_v1.json').readAsStringSync();
  final complex = File(
    'docs/examples/study_roadmap_v1.json',
  ).readAsStringSync();

  test('both published examples validate; prompt embeds the exact schema', () {
    expect(importer.validate(simple)['title'], 'Prepare for a local 5K');
    expect(importer.validate(complex)['tracks'], hasLength(2));
    expect(importer.formattingPrompt, contains(importer.schemaText));
    expect(
      importer.correctionPrompt('tracks[0].title'),
      contains('tracks[0].title'),
    );
  });
  test('empty phases and task lists are valid', () {
    final data = jsonDecode(simple) as Map<String, dynamic>;
    (data['tracks'] as List).first['phases'] = [];
    expect(importer.validate(jsonEncode(data))['tracks'], hasLength(1));
    (data['tracks'] as List).first['phases'] = [
      {'title': 'Later', 'tasks': []},
    ];
    expect(importer.validate(jsonEncode(data))['title'], isNotEmpty);
  });
  test('unsupported version, syntax, root, required field and extra field', () {
    expect(() => importer.validate('```json'), throwsFormatException);
    expect(() => importer.validate('[]'), throwsFormatException);
    for (final (field, value) in [
      ('schema_version', 2),
      ('title', null),
      ('unexpected', true),
    ]) {
      final data = jsonDecode(simple) as Map<String, dynamic>;
      data[field] = value;
      expect(() => importer.validate(jsonEncode(data)), throwsFormatException);
    }
  });
  test(
    'reports nested paths, invalid dates, numeric values, URL schemes and Unicode',
    () {
      final data = jsonDecode(simple) as Map<String, dynamic>;
      final task =
          (((data['tracks'] as List).first['phases'] as List).first['tasks']
                      as List)
                  .first
              as Map;
      task['estimated_hours'] = -1;
      expect(
        () => importer.validate(jsonEncode(data)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'path',
            contains('tracks[0].phases[0].tasks[0].estimated_hours'),
          ),
        ),
      );
      task['estimated_hours'] = 1.5;
      task['target_date'] = '2027-02-30';
      expect(() => importer.validate(jsonEncode(data)), throwsFormatException);
      task['target_date'] = '2027-03-01';
      task['resources'] = [
        {'title': 'bad', 'type': 'website', 'url': 'javascript:alert(1)'},
      ];
      expect(() => importer.validate(jsonEncode(data)), throwsFormatException);
      task['resources'] = [
        {'title': 'A book', 'type': 'book', 'url': null},
      ];
      task['title'] = '数学 📘';
      expect(importer.validate(jsonEncode(data))['tracks'], hasLength(1));
    },
  );
  test('rejects oversized input and excess tasks', () {
    expect(
      () => importer.validate(' ' * (PlanImport.maxBytes + 1)),
      throwsFormatException,
    );
    final data = jsonDecode(simple) as Map<String, dynamic>;
    final phase =
        ((data['tracks'] as List).first['phases'] as List).first as Map;
    phase['tasks'] = List.generate(301, (i) => {'title': 'Task $i'});
    expect(() => importer.validate(jsonEncode(data)), throwsFormatException);
    phase['tasks'] = List.generate(300, (i) => {'title': 'Task $i'});
    (data['tracks'] as List).addAll(
      List.generate(
        3,
        (i) => {
          'title': 'Track $i',
          'phases': [
            {
              'title': 'Phase',
              'tasks': List.generate(300, (j) => {'title': 'Task $j'}),
            },
          ],
        },
      ),
    );
    expect(() => importer.validate(jsonEncode(data)), throwsFormatException);
  });
}
