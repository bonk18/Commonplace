import 'dart:convert';

/// Public import contract: pass the bundled import_schema_v1.json as [schemaText].
/// This intentionally understands only the schema keywords used by that file.
/// No imported content is executed, repaired, or silently rewritten.
Map<String, dynamic> validatePlanPayload(List<String> payload) =>
    PlanImport(payload[0]).validate(payload[1]);

class PlanImport {
  PlanImport(String schemaText)
    : schemaText = schemaText,
      _schema = jsonDecode(schemaText) as Map<String, dynamic>;

  final String schemaText;
  final Map<String, dynamic> _schema;
  static const maxBytes = 2 * 1024 * 1024;

  Map<String, dynamic> validate(String jsonText) {
    if (utf8.encode(jsonText).length > maxBytes) {
      throw const FormatException('Plan JSON exceeds 2 MB.');
    }
    late final Object? value;
    try {
      value = jsonDecode(jsonText);
    } on FormatException {
      throw const FormatException(
        'Invalid JSON syntax. Paste a JSON object without Markdown fences.',
      );
    }
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object at the root.');
    }
    if (value['schema_version'] != 1) {
      throw const FormatException(
        'schema_version: Only version 1 is supported.',
      );
    }
    _check(value, _schema, 'plan');
    var tasks = 0;
    var resources = (value['resources'] as List?)?.length ?? 0;
    for (final track in value['tracks'] as List) {
      final t = track as Map;
      resources += (t['resources'] as List?)?.length ?? 0;
      for (final phase in t['phases'] as List) {
        final p = phase as Map;
        resources += (p['resources'] as List?)?.length ?? 0;
        for (final task in p['tasks'] as List) {
          tasks++;
          resources += ((task as Map)['resources'] as List?)?.length ?? 0;
        }
      }
    }
    if (tasks > 1000) {
      throw const FormatException('tracks: Plan exceeds 1000 tasks.');
    }
    if (resources > 2000) {
      throw const FormatException('resources: Plan exceeds 2000 resources.');
    }
    return value;
  }

  void _check(Object? value, Map<String, dynamic> rule, String path) {
    if (rule.containsKey(r'$ref')) {
      final ref = rule[r'$ref'] as String;
      final name = ref.split('/').last;
      _check(
        value,
        (_schema[r'$defs'] as Map)[name] as Map<String, dynamic>,
        path,
      );
      return;
    }
    final kinds = rule['type'] is List ? rule['type'] as List : [rule['type']];
    final matches = kinds.any(
      (kind) => switch (kind) {
        'object' => value is Map<String, dynamic>,
        'array' => value is List,
        'string' => value is String,
        'integer' => value is int,
        'number' => value is num && value.isFinite,
        'boolean' => value is bool,
        'null' => value == null,
        _ => false,
      },
    );
    if (!matches) _error(path, 'Expected ${kinds.join(' or ')}.');
    if (rule['enum'] is List && !(rule['enum'] as List).contains(value)) {
      _error(path, 'Expected one of ${(rule['enum'] as List).join(', ')}.');
    }
    if (value is Map<String, dynamic>) {
      final props = rule['properties'] as Map<String, dynamic>;
      for (final field in rule['required'] as List? ?? []) {
        if (!value.containsKey(field)) {
          _error('$path.$field', 'Required field is missing.');
        }
      }
      for (final entry in value.entries) {
        if (!props.containsKey(entry.key)) {
          _error('$path.${entry.key}', 'Unsupported field.');
        }
        _check(
          entry.value,
          props[entry.key] as Map<String, dynamic>,
          path == 'plan' ? entry.key : '$path.${entry.key}',
        );
      }
    } else if (value is List) {
      final min = rule['minItems'] as int? ?? 0;
      final max = rule['maxItems'] as int?;
      if (value.length < min || (max != null && value.length > max)) {
        _error(path, 'Expected $min to ${max ?? 'unlimited'} items.');
      }
      for (var i = 0; i < value.length; i++) {
        _check(value[i], rule['items'] as Map<String, dynamic>, '$path[$i]');
      }
    } else if (value is String) {
      if (value.contains('\u0000')) {
        _error(path, 'NUL characters are not allowed.');
      }
      if (value.runes.length > (rule['maxLength'] as int? ?? maxBytes) ||
          (rule['minLength'] != null && value.trim().isEmpty)) {
        _error(
          path,
          'Expected a non-empty string within ${rule['maxLength']} characters.',
        );
      }
      if (rule['pattern'] != null &&
          !RegExp(rule['pattern'] as String).hasMatch(value)) {
        _error(path, 'Expected an http:// or https:// URL.');
      }
      if (rule['format'] == 'date' &&
          (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) ||
              DateTime.tryParse(value) == null ||
              _dateKey(DateTime.parse(value)) != value)) {
        _error(path, 'Expected a real ISO date (YYYY-MM-DD).');
      }
      if (rule['pattern'] != null) {
        final uri = Uri.tryParse(value);
        if (uri == null ||
            !['https', 'http'].contains(uri.scheme) ||
            !uri.hasAuthority ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty) {
          _error(
            path,
            'Expected an http:// or https:// URL without credentials.',
          );
        }
      }
    } else if (value is num) {
      final min = rule['minimum'] as num?;
      final max = rule['maximum'] as num?;
      if ((min != null && value < min) || (max != null && value > max)) {
        _error(path, 'Expected a number from $min to $max.');
      }
    }
  }

  static String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Never _error(String path, String message) =>
      throw FormatException('$path: $message');

  String get formattingPrompt =>
      '''Convert the existing plan in this conversation to the exact Commonplace JSON schema below. You are formatting an existing plan, not creating a new one. Preserve its content and intent, all meaningful tasks, their order within each sequence, independent parallel tracks, stated resources and links, deadlines, and estimated effort. Do not invent tasks, checklists, dependencies, prerequisites, deadlines, estimates, or resources. Do not omit tasks. Mark a task completed only if explicitly stated. Use empty or null optional fields where unknown. Use one track for a simple plan, with an empty phases or tasks array if needed. Array order is the display order. Estimated effort is hours as a non-negative number or null. Date-only fields use YYYY-MM-DD. Resources may have no URL. Do not generate IDs, SQL, HTML or executable content. If a description is long, condense it into concise key bullet points within that JSON description string instead of long paragraphs. Preserve important details; use escaped newline characters (\\n) between bullet points so the JSON remains valid. Return the JSON in a code window: one fenced ```json code block containing only the valid JSON object with schema_version 1. Do not include commentary outside the code block.

The canonical JSON Schema (Draft 2020-12) is:
$schemaText''';

  String correctionPrompt(String error) =>
      '''The Commonplace plan JSON failed validation: $error
Preserve the complete original plan content, all tasks and their order. Fix only the JSON/schema error. Do not invent details. If a description is long, use concise key bullet points within its JSON string instead of long paragraphs, with escaped newlines (\\n) between bullets; keep important details. Return the corrected JSON in a code window: one fenced ```json code block containing only the valid JSON object. Do not include commentary outside the code block.

The canonical schema is:
$schemaText''';
}
