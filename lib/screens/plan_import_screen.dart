import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/plan_import.dart';
import '../services/plan_store.dart';
import '../widgets/app_shell.dart';

class PlanImportScreen extends StatefulWidget {
  const PlanImportScreen({super.key, this.store});
  final PlanStore? store;

  @override
  State<PlanImportScreen> createState() => _PlanImportScreenState();
}

class _PlanImportScreenState extends State<PlanImportScreen> {
  final _text = TextEditingController();
  late final PlanStore _store = widget.store ?? PlanStore();
  String? _schema;
  String? _error;
  Map<String, dynamic>? _preview;
  bool _busy = false;
  final _expanded = <String>{};

  Widget _resources(Map item) => Column(
    children: [
      for (final r in item['resources'] as List? ?? [])
        ListTile(
          leading: const Icon(Icons.link_outlined),
          title: Text((r as Map)['title'] as String),
          subtitle: Text(
            [
              r['type'],
              if (r['url'] != null) r['url'],
              if (r['notes'] != null) r['notes'],
            ].join(' · '),
          ),
        ),
    ],
  );

  @override
  void initState() {
    super.initState();
    rootBundle
        .loadString('assets/plans/import_schema_v1.json')
        .then((value) {
          if (mounted) setState(() => _schema = value);
        })
        .catchError((Object error) {
          if (mounted) {
            setState(() => _error = 'Could not load the import schema.');
          }
        });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _copy(String content) async {
    await Clipboard.setData(ClipboardData(text: content));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Copied to clipboard')));
    }
  }

  Future<void> _validate() async {
    if (_schema == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _preview = null;
    });
    try {
      final value = await compute(validatePlanPayload, [_schema!, _text.text]);
      if (mounted) setState(() => _preview = value);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not validate this JSON.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    if (_preview == null || _schema == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import this plan?'),
        content: const Text(
          'This creates a new independent plan. Importing the same JSON again creates another plan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import plan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _store.importJson(_text.text, PlanImport(_schema!));
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _preview = null;
          _error = error is FormatException
              ? error.message
              : 'Import failed. No plan was saved.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _preview;
    final tracks = data?['tracks'] as List? ?? [];
    final phases = tracks.fold<int>(
      0,
      (n, t) => n + ((t as Map)['phases'] as List).length,
    );
    final tasks = tracks.fold<int>(
      0,
      (n, t) =>
          n +
          ((t as Map)['phases'] as List).fold<int>(
            0,
            (m, p) => m + ((p as Map)['tasks'] as List).length,
          ),
    );
    var effort = 0.0;
    for (final track in tracks) {
      for (final phase in (track as Map)['phases'] as List) {
        for (final task in (phase as Map)['tasks'] as List) {
          effort += ((task as Map)['estimated_hours'] as num?)?.toDouble() ?? 0;
        }
      }
    }
    return AppShell(
      title: 'Import plan',
      selectedIndex: 5,
      allowBack: true,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Already have a plan in an LLM conversation? Copy this prompt into that same conversation. Noti never sends your plan to an AI service.',
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _schema == null
                ? null
                : () => _copy(PlanImport(_schema!).formattingPrompt),
            icon: const Icon(Icons.copy_outlined),
            label: const Text('Copy formatting prompt'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Use the code window’s Copy button, then paste the JSON below. If copying manually, leave out the ``` markers. No API key or account is needed.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            minLines: 6,
            maxLines: 12,
            onChanged: (_) {
              if (_preview != null || _error != null) {
                setState(() {
                  _preview = null;
                  _error = null;
                });
              }
            },
            decoration: const InputDecoration(
              labelText: 'Plan JSON',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.secondary),
            ),
            OutlinedButton.icon(
              onPressed: _schema == null
                  ? null
                  : () => _copy(PlanImport(_schema!).correctionPrompt(_error!)),
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy correction prompt'),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy || _schema == null ? null : _validate,
            child: Text(_busy ? 'Working…' : 'Validate and preview'),
          ),
          if (data != null) ...[
            const SizedBox(height: 20),
            Text(
              data['title'] as String,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if ((data['description'] as String? ?? '').isNotEmpty)
              Text(data['description'] as String),
            Text(
              '${tracks.length} tracks · $phases phases · $tasks tasks · ${(data['milestones'] as List? ?? []).length} milestones',
            ),
            if (effort > 0)
              Text('Estimated effort: $effort hours (where provided)'),
            _resources(data),
            for (final (trackIndex, track) in tracks.indexed)
              ExpansionTile(
                key: ValueKey('preview-track-$trackIndex'),
                title: Text((track as Map)['title'] as String),
                onExpansionChanged: (value) => setState(() {
                  if (value) {
                    _expanded.add('t$trackIndex');
                  } else {
                    _expanded.remove('t$trackIndex');
                  }
                }),
                children: [
                  if (_expanded.contains('t$trackIndex')) ...[
                    _resources(track),
                    for (final (phaseIndex, phase)
                        in (track['phases'] as List).indexed)
                      ExpansionTile(
                        key: ValueKey('preview-phase-$trackIndex-$phaseIndex'),
                        title: Text((phase as Map)['title'] as String),
                        onExpansionChanged: (value) => setState(() {
                          final key = 'p$trackIndex-$phaseIndex';
                          if (value) {
                            _expanded.add(key);
                          } else {
                            _expanded.remove(key);
                          }
                        }),
                        children: [
                          if (_expanded.contains(
                            'p$trackIndex-$phaseIndex',
                          )) ...[
                            _resources(phase),
                            for (final task in phase['tasks'] as List)
                              Column(
                                children: [
                                  ListTile(
                                    title: Text(
                                      (task as Map)['title'] as String,
                                    ),
                                    subtitle: task['target_date'] == null
                                        ? null
                                        : Text(
                                            'Finish by: ${task['target_date']}',
                                          ),
                                  ),
                                  _resources(task),
                                ],
                              ),
                          ],
                        ],
                      ),
                  ],
                ],
              ),
            if ((data['milestones'] as List? ?? []).isNotEmpty)
              ExpansionTile(
                title: const Text('Milestones'),
                children: [
                  for (final milestone in data['milestones'] as List)
                    ListTile(
                      title: Text((milestone as Map)['title'] as String),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            FilledButton(
              key: const ValueKey('confirmPlanImport'),
              onPressed: _busy ? null : _import,
              child: const Text('Import plan'),
            ),
          ],
        ],
      ),
    );
  }
}
