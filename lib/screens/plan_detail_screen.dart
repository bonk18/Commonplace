import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_database.dart';
import '../services/plan_store.dart';
import '../widgets/app_shell.dart';
import 'plan_timeline_screen.dart';

class PlanDetailScreen extends StatefulWidget {
  const PlanDetailScreen({super.key, required this.planId, this.store});
  final String planId;
  final PlanStore? store;
  @override
  State<PlanDetailScreen> createState() => _PlanDetailScreenState();
}

class _PlanDetailScreenState extends State<PlanDetailScreen> {
  late final PlanStore _store = widget.store ?? PlanStore();
  Map<String, List<Map<String, Object?>>>? _data;
  Map<String, Map<String, int>> _progress = {};
  Map<String, List<Map<String, Object?>>> _resourceBuckets = {};
  String? _error;
  final _expandedTracks = <String>{};
  final _expandedPhases = <String>{};
  int _expansionRevision = 0;

  void _openPath(String trackId, [String? phaseId]) {
    _expandedTracks.add(trackId);
    if (phaseId != null) _expandedPhases.add(phaseId);
    _expansionRevision++;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final detail = await _store.detail(widget.planId);
      final progress = await _store.progress(widget.planId);
      final buckets = <String, List<Map<String, Object?>>>{};
      for (final resource in detail['resources']!) {
        for (final field in [
          'plan_uuid',
          'track_uuid',
          'phase_uuid',
          'task_uuid',
        ]) {
          if (resource[field] is String) {
            buckets
                .putIfAbsent(resource[field] as String, () => [])
                .add(resource);
          }
        }
      }
      if (mounted) {
        setState(() {
          _data = detail;
          _progress = progress;
          _resourceBuckets = buckets;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load this plan.');
    }
  }

  Future<void> _action(Future<void> Function() operation) async {
    try {
      await operation();
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save this change.')),
        );
      }
    }
  }

  Future<String?> _ask(String heading, {String initial = ''}) async {
    var title = initial;
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(heading),
        content: TextFormField(
          initialValue: initial,
          onChanged: (value) => title = value,
          autofocus: true,
          maxLength: 160,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, title.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    return value?.isNotEmpty == true ? value : null;
  }

  Future<({String title, String? targetDate})?> _askTask(
    String heading, {
    bool milestone = false,
  }) async {
    var title = '';
    DateTime? finishBy;
    return showDialog<({String title, String? targetDate})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(heading),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                autofocus: true,
                onChanged: (value) => title = value,
                maxLength: 160,
                decoration: InputDecoration(
                  labelText: milestone ? 'Milestone title' : 'Task title',
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: finishBy ?? DateTime.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null && ctx.mounted) {
                          refresh(() => finishBy = picked);
                        }
                      },
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        '${milestone ? 'Target date' : 'Finish by'}: ${finishBy == null ? 'Not set' : AppDatabase.dateKey(finishBy!)}',
                      ),
                    ),
                  ),
                  if (finishBy != null)
                    IconButton(
                      tooltip: milestone
                          ? 'Clear target date'
                          : 'Clear finish-by date',
                      icon: const Icon(Icons.close),
                      onPressed: () => refresh(() => finishBy = null),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (title.trim().isEmpty) return;
                Navigator.pop(dialogContext, (
                  title: title.trim(),
                  targetDate: finishBy == null
                      ? null
                      : AppDatabase.dateKey(finishBy!),
                ));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _add(String table, String parent, String title) async {
    if (table == 'plan_tasks' || table == 'plan_milestones') {
      final task = await _askTask(title, milestone: table == 'plan_milestones');
      if (task != null) {
        await _action(() async {
          await _store.add(
            table,
            parent,
            task.title,
            targetDate: task.targetDate,
          );
        });
      }
      return;
    }
    final value = await _ask(title);
    if (value != null) {
      await _action(() async {
        final id = await _store.add(table, parent, value);
        if (table == 'plan_tracks') _openPath(id);
        if (table == 'plan_phases') _openPath(parent, id);
      });
    }
  }

  Future<Map<String, Object?>?> _choose(
    String heading,
    List<Map<String, Object?>> options,
  ) => showDialog<Map<String, Object?>>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(heading),
      children: [
        for (final option in options)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, option),
            child: Text(option['title'] as String),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );

  Future<void> _quickAddTask() async {
    final tracks = _data!['tracks']!;
    if (tracks.isEmpty) return;
    final track = tracks.length == 1
        ? tracks.single
        : await _choose('Choose a track', tracks);
    if (track != null && mounted) await _addTaskToTrack(track);
  }

  Future<void> _addTaskToTrack(Map<String, Object?> track) async {
    final trackId = track['uuid'] as String;
    final phases = _data!['phases']!
        .where((phase) => phase['track_uuid'] == trackId)
        .toList();
    final phase = phases.length <= 1
        ? phases.firstOrNull
        : await _choose('Choose a phase', phases);
    if ((phases.length > 1 && phase == null) || !mounted) return;
    final task = await _askTask(
      'Add task to ${phase?['title'] ?? track['title']}',
    );
    if (task == null || !mounted) return;
    await _action(() async {
      final phaseId =
          phase?['uuid'] as String? ??
          await _store.add('plan_phases', trackId, 'Tasks');
      await _store.add(
        'plan_tasks',
        phaseId,
        task.title,
        targetDate: task.targetDate,
      );
      _openPath(trackId, phaseId);
    });
  }

  Future<void> _edit(String table, Map<String, Object?> row) async {
    var title = row['title'] as String;
    var description = row['description'] as String? ?? '';
    var effort = row['estimated_hours']?.toString() ?? '';
    DateTime? target = DateTime.tryParse(row['target_date'] as String? ?? '');
    final value = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('Edit item'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: title,
                  onChanged: (value) => title = value,
                  maxLength: 160,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                TextFormField(
                  initialValue: description,
                  onChanged: (value) => description = value,
                  maxLength: 4000,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                if (table == 'plan_tasks')
                  TextFormField(
                    initialValue: effort,
                    onChanged: (value) => effort = value,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Estimated hours (optional)',
                    ),
                  ),
                if ([
                  'plans',
                  'plan_phases',
                  'plan_tasks',
                  'plan_milestones',
                ].contains(table))
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: target ?? DateTime.now(),
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null && ctx.mounted) {
                              refresh(() => target = picked);
                            }
                          },
                          child: Text(
                            table == 'plan_tasks'
                                ? 'Finish by: ${target == null ? 'Not set' : AppDatabase.dateKey(target!)}'
                                : target == null
                                ? 'Set target date'
                                : 'Target ${AppDatabase.dateKey(target!)}',
                          ),
                        ),
                      ),
                      if (target != null)
                        IconButton(
                          tooltip: table == 'plan_tasks'
                              ? 'Clear finish-by date'
                              : 'Clear target date',
                          icon: const Icon(Icons.close),
                          onPressed: () => refresh(() => target = null),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (title.trim().isEmpty) return;
                final hours = effort.trim().isEmpty
                    ? null
                    : num.tryParse(effort.trim());
                if (table == 'plan_tasks' &&
                    effort.trim().isNotEmpty &&
                    (hours == null || hours < 0 || hours > 10000)) {
                  return;
                }
                Navigator.pop(dialogContext, <String, Object?>{
                  'title': title.trim(),
                  'description': description,
                  if (table == 'plan_tasks') 'estimated_hours': hours,
                  if ([
                    'plans',
                    'plan_phases',
                    'plan_tasks',
                    'plan_milestones',
                  ].contains(table))
                    'target_date': target == null
                        ? null
                        : AppDatabase.dateKey(target!),
                });
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (value != null) {
      await _action(() => _store.update(table, row['uuid'] as String, value));
    }
  }

  Future<void> _delete(String table, Map<String, Object?> row) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${row['title']}?'),
        content: const Text(
          'This also removes its child items. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await _action(() => _store.delete(table, row['uuid'] as String));
    }
  }

  String _taskCountLabel(String id) {
    final counts = _progress[id] ?? {'completed': 0, 'total': 0};
    return '${counts['completed']} / ${counts['total']} tasks';
  }

  Widget _count(String id) {
    final counts = _progress[id] ?? {'completed': 0, 'total': 0};
    final done = counts['completed']!;
    final total = counts['total']!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$done / $total tasks · ${total == 0 ? '0' : (done * 100 / total).toStringAsFixed(1)}%',
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: total == 0 ? 0 : done / total,
          color: const Color(0xFF4CAF50),
          backgroundColor: const Color(0xFF4B5258),
        ),
      ],
    );
  }

  Widget _resourceList(String ownerField, String id) {
    final rows = _resourceBuckets[id] ?? <Map<String, Object?>>[];
    return Column(
      children: [
        for (final r in rows)
          ListTile(
            leading: const Icon(Icons.link_outlined),
            title: Text(r['title'] as String),
            subtitle: Text(
              [
                if ((r['url'] as String?)?.isNotEmpty == true)
                  r['url'] as String,
                if ((r['notes'] as String).isNotEmpty) r['notes'] as String,
              ].join(' · '),
            ),
            onTap: r['url'] == null
                ? null
                : () async {
                    await Clipboard.setData(
                      ClipboardData(text: r['url'] as String),
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Resource link copied')),
                      );
                    }
                  },
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Edit resource',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _resourceEditor(
                    ownerField.split('_').first,
                    id,
                    existing: r,
                  ),
                ),
                IconButton(
                  tooltip: 'Delete resource',
                  icon: const Icon(Icons.close),
                  onPressed: () => _delete('plan_resources', r),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _addResource(String owner, String parent) =>
      _resourceEditor(owner, parent);

  Future<void> _resourceEditor(
    String owner,
    String parent, {
    Map<String, Object?>? existing,
  }) async {
    var title = existing?['title'] as String? ?? '';
    var url = existing?['url'] as String? ?? '';
    var notes = existing?['notes'] as String? ?? '';
    String type = existing?['type'] as String? ?? 'text';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(existing == null ? 'Add resource' : 'Edit resource'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: title,
                  onChanged: (value) => title = value,
                  maxLength: 160,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: [
                    for (final kind in [
                      'text',
                      'website',
                      'youtube',
                      'github',
                      'book',
                      'course',
                    ])
                      DropdownMenuItem(value: kind, child: Text(kind)),
                  ],
                  onChanged: (value) => refresh(() => type = value ?? 'text'),
                ),
                TextFormField(
                  initialValue: url,
                  onChanged: (value) => url = value,
                  maxLength: 2048,
                  decoration: const InputDecoration(
                    labelText: 'URL (optional)',
                  ),
                ),
                TextFormField(
                  initialValue: notes,
                  onChanged: (value) => notes = value,
                  maxLength: 4000,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(existing == null ? 'Add' : 'Save'),
            ),
          ],
        ),
      ),
    );
    final name = title.trim();
    final link = url.trim();
    final note = notes.trim();
    if (confirmed != true || name.isEmpty) return;
    await _action(() async {
      if (existing != null) {
        await _store.update('plan_resources', existing['uuid'] as String, {
          'title': name,
          'type': type,
          'url': link.isEmpty ? null : link,
          'notes': note,
        });
      } else {
        await _store.addResource(
          owner,
          parent,
          name,
          type: type,
          url: link.isEmpty ? null : link,
          notes: note,
        );
      }
    });
  }

  Widget _menu(
    String table,
    Map<String, Object?> row, {
    VoidCallback? up,
    VoidCallback? down,
  }) => PopupMenuButton<String>(
    tooltip: 'Options for ${row['title']}',
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    onSelected: (choice) {
      if (choice == 'edit') _edit(table, row);
      if (choice == 'delete') _delete(table, row);
      if (choice == 'resource') {
        final owner = {
          'plan_tracks': 'track',
          'plan_phases': 'phase',
          'plan_tasks': 'task',
        }[table];
        if (owner != null) _addResource(owner, row['uuid'] as String);
      }
      if (choice == 'up') up?.call();
      if (choice == 'down') down?.call();
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'edit', child: Text('Edit')),
      if (['plan_tracks', 'plan_phases', 'plan_tasks'].contains(table))
        const PopupMenuItem(value: 'resource', child: Text('Add resource')),
      if (up != null) const PopupMenuItem(value: 'up', child: Text('Move up')),
      if (down != null)
        const PopupMenuItem(value: 'down', child: Text('Move down')),
      const PopupMenuItem(value: 'delete', child: Text('Delete')),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final tasksByPhase = <Object?, List<Map<String, Object?>>>{};
    for (final task in data?['tasks'] ?? <Map<String, Object?>>[]) {
      tasksByPhase.putIfAbsent(task['phase_uuid'], () => []).add(task);
    }
    final phasesByTrack = <Object?, List<Map<String, Object?>>>{};
    for (final phase in data?['phases'] ?? <Map<String, Object?>>[]) {
      phasesByTrack.putIfAbsent(phase['track_uuid'], () => []).add(phase);
    }
    final plan = data?['plans']?.first;
    return AppShell(
      title: plan?['title'] as String? ?? 'Plan',
      selectedIndex: 5,
      allowBack: true,
      body: _error != null
          ? Center(child: Text(_error!))
          : data == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        plan!['title'] as String,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'View timeline',
                      icon: const Icon(Icons.timeline_outlined),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PlanTimelineScreen(
                            planId: widget.planId,
                            store: _store,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Edit plan',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _edit('plans', plan),
                    ),
                  ],
                ),
                if ((plan['description'] as String).isNotEmpty)
                  Text(plan['description'] as String),
                const SizedBox(height: 12),
                _count('plan'),
                const SizedBox(height: 12),
                Builder(
                  builder: (context) {
                    final remaining = data['tasks']!
                        .where(
                          (t) =>
                              t['completed'] != 1 &&
                              t['estimated_hours'] != null,
                        )
                        .fold<double>(
                          0,
                          (sum, t) =>
                              sum + (t['estimated_hours'] as num).toDouble(),
                        );
                    return remaining == 0
                        ? const SizedBox.shrink()
                        : Text(
                            'Estimated remaining effort: $remaining hours (where provided)',
                          );
                  },
                ),
                if (data['tracks']!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _quickAddTask,
                    icon: const Icon(Icons.add),
                    label: const Text('Add task'),
                  ),
                ],
                const SizedBox(height: 24),
                Text('Tracks', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Each track contains phases. Tasks go inside a phase.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                for (final (trackIndex, track) in data['tracks']!.indexed)
                  Card(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: ExpansionTile(
                      key: ValueKey(
                        'track-${track['uuid']}-$_expansionRevision',
                      ),
                      initiallyExpanded: _expandedTracks.contains(
                        track['uuid'],
                      ),
                      onExpansionChanged: (expanded) => setState(() {
                        if (expanded) {
                          _expandedTracks.add(track['uuid'] as String);
                        } else {
                          _expandedTracks.remove(track['uuid']);
                        }
                      }),
                      title: Text(track['title'] as String),
                      subtitle: Text(
                        'Track · ${_taskCountLabel(track['uuid'] as String)}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _expandedTracks.contains(track['uuid'])
                                ? Icons.expand_less
                                : Icons.expand_more,
                          ),
                          _menu(
                            'plan_tracks',
                            track,
                            up: trackIndex == 0
                                ? null
                                : () => _action(
                                    () => _store.moveTrack(
                                      track['uuid'] as String,
                                      data['tracks']![trackIndex - 1]['uuid']
                                          as String,
                                    ),
                                  ),
                            down: trackIndex == data['tracks']!.length - 1
                                ? null
                                : () => _action(
                                    () => _store.moveTrack(
                                      track['uuid'] as String,
                                      data['tracks']![trackIndex + 1]['uuid']
                                          as String,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                      children: [
                        if (_expandedTracks.contains(track['uuid'])) ...[
                          _resourceList('track_uuid', track['uuid'] as String),
                          for (final (phaseIndex, phase)
                              in (phasesByTrack[track['uuid']] ??
                                      <Map<String, Object?>>[])
                                  .indexed)
                            Card(
                              child: ExpansionTile(
                                key: ValueKey(
                                  'phase-${phase['uuid']}-$_expansionRevision',
                                ),
                                initiallyExpanded: _expandedPhases.contains(
                                  phase['uuid'],
                                ),
                                onExpansionChanged: (expanded) => setState(() {
                                  if (expanded) {
                                    _expandedPhases.add(
                                      phase['uuid'] as String,
                                    );
                                  } else {
                                    _expandedPhases.remove(phase['uuid']);
                                  }
                                }),
                                title: Text(phase['title'] as String),
                                subtitle: Text(
                                  'Phase · ${_taskCountLabel(phase['uuid'] as String)}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _expandedPhases.contains(phase['uuid'])
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                    ),
                                    _menu(
                                      'plan_phases',
                                      phase,
                                      up: phaseIndex == 0
                                          ? null
                                          : () => _action(
                                              () => _store.movePhase(
                                                phase['uuid'] as String,
                                                phasesByTrack[track['uuid']]![phaseIndex -
                                                        1]['uuid']
                                                    as String,
                                              ),
                                            ),
                                      down:
                                          phaseIndex ==
                                              phasesByTrack[track['uuid']]!
                                                      .length -
                                                  1
                                          ? null
                                          : () => _action(
                                              () => _store.movePhase(
                                                phase['uuid'] as String,
                                                phasesByTrack[track['uuid']]![phaseIndex +
                                                        1]['uuid']
                                                    as String,
                                              ),
                                            ),
                                    ),
                                  ],
                                ),
                                children: [
                                  if (_expandedPhases.contains(
                                    phase['uuid'],
                                  )) ...[
                                    _resourceList(
                                      'phase_uuid',
                                      phase['uuid'] as String,
                                    ),
                                    for (final (index, task)
                                        in (tasksByPhase[phase['uuid']] ??
                                                <Map<String, Object?>>[])
                                            .indexed)
                                      Builder(
                                        builder: (context) {
                                          final siblings =
                                              tasksByPhase[phase['uuid']]!;
                                          return Column(
                                            children: [
                                              ListTile(
                                                leading: Checkbox(
                                                  shape: const CircleBorder(),
                                                  value: task['completed'] == 1,
                                                  onChanged: (v) => _action(
                                                    () =>
                                                        _store.setTaskCompleted(
                                                          task['uuid']
                                                              as String,
                                                          v ?? false,
                                                        ),
                                                  ),
                                                ),
                                                title: Text(
                                                  task['title'] as String,
                                                ),
                                                subtitle: Text(
                                                  [
                                                    if ((task['description']
                                                            as String)
                                                        .isNotEmpty)
                                                      task['description']
                                                          as String,
                                                    if (task['estimated_hours'] !=
                                                        null)
                                                      '${task['estimated_hours']} hours',
                                                    if (task['target_date'] !=
                                                        null)
                                                      'Finish by: ${task['target_date']}',
                                                  ].join(' · '),
                                                ),
                                                trailing: _menu(
                                                  'plan_tasks',
                                                  task,
                                                  up: index == 0
                                                      ? null
                                                      : () => _action(
                                                          () => _store.moveTask(
                                                            task['uuid']
                                                                as String,
                                                            siblings[index -
                                                                    1]['uuid']
                                                                as String,
                                                          ),
                                                        ),
                                                  down:
                                                      index ==
                                                          siblings.length - 1
                                                      ? null
                                                      : () => _action(
                                                          () => _store.moveTask(
                                                            task['uuid']
                                                                as String,
                                                            siblings[index +
                                                                    1]['uuid']
                                                                as String,
                                                          ),
                                                        ),
                                                ),
                                              ),
                                              _resourceList(
                                                'task_uuid',
                                                task['uuid'] as String,
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    if ((tasksByPhase[phase['uuid']] ?? [])
                                        .isEmpty)
                                      const Padding(
                                        padding: EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        child: Text(
                                          'No tasks in this phase yet',
                                        ),
                                      ),
                                    TextButton.icon(
                                      onPressed: () => _add(
                                        'plan_tasks',
                                        phase['uuid'] as String,
                                        'Add task',
                                      ),
                                      icon: const Icon(Icons.add),
                                      label: const Text('Add task to phase'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          if (!data['phases']!.any(
                            (p) => p['track_uuid'] == track['uuid'],
                          ))
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Text('No phases in this track yet'),
                            ),
                          Wrap(
                            spacing: 8,
                            children: [
                              TextButton.icon(
                                onPressed: () => _addTaskToTrack(track),
                                icon: const Icon(Icons.add),
                                label: const Text('Add task'),
                              ),
                              TextButton.icon(
                                onPressed: () => _add(
                                  'plan_phases',
                                  track['uuid'] as String,
                                  'Add phase',
                                ),
                                icon: const Icon(Icons.add),
                                label: const Text('Add phase'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                TextButton.icon(
                  onPressed: () =>
                      _add('plan_tracks', widget.planId, 'Add track'),
                  icon: const Icon(Icons.add),
                  label: const Text('Add track'),
                ),
                const SizedBox(height: 12),
                _resourceList('plan_uuid', widget.planId),
                TextButton.icon(
                  onPressed: () => _addResource('plan', widget.planId),
                  icon: const Icon(Icons.add),
                  label: const Text('Add plan resource'),
                ),
                const Divider(),
                Text(
                  'Milestones',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final milestone in data['milestones']!)
                  ListTile(
                    leading: Checkbox(
                      shape: const CircleBorder(),
                      value: milestone['completed'] == 1,
                      onChanged: (v) => _action(
                        () => _store.setMilestoneCompleted(
                          milestone['uuid'] as String,
                          v ?? false,
                        ),
                      ),
                    ),
                    title: Text(milestone['title'] as String),
                    subtitle: milestone['target_date'] == null
                        ? null
                        : Text('Target ${milestone['target_date']}'),
                    trailing: _menu('plan_milestones', milestone),
                  ),
                TextButton.icon(
                  onPressed: () =>
                      _add('plan_milestones', widget.planId, 'Add milestone'),
                  icon: const Icon(Icons.add),
                  label: const Text('Add milestone'),
                ),
              ],
            ),
    );
  }
}
