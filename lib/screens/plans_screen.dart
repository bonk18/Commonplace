import 'package:material_ui/material_ui.dart';

import '../services/plan_store.dart';
import '../widgets/app_shell.dart';
import 'plan_detail_screen.dart';
import 'plan_import_screen.dart';

class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key, this.store});
  final PlanStore? store;
  static const routeName = '/plans';
  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  late final PlanStore _store = widget.store ?? PlanStore();
  List<Map<String, Object?>>? _plans;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final plans = await _store.listPlans();
      if (mounted) {
        setState(() {
          _plans = plans;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load plans.');
    }
  }

  Future<String?> _titleDialog(String heading, {String initial = ''}) async {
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
          decoration: const InputDecoration(labelText: 'Plan title'),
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

  Future<void> _change(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save this plan change.')),
        );
      }
    }
  }

  Future<void> _create() async {
    final title = await _titleDialog('Create plan');
    if (title == null || !mounted) return;
    try {
      final id = await _store.createPlan(title);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlanDetailScreen(planId: id, store: _store),
        ),
      );
      if (mounted) await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not create plan.')));
      }
    }
  }

  Future<void> _delete(Map<String, Object?> plan) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${plan['title']}?'),
        content: const Text(
          'All tracks, phases and tasks in this plan will be removed.',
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
      await _change(() => _store.delete('plans', plan['uuid'] as String));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppShell(
      title: 'Plans',
      selectedIndex: 5,
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  TextButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            )
          : _plans == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _create,
                        icon: const Icon(Icons.add),
                        label: const Text('Create plan'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final imported = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PlanImportScreen(store: _store),
                            ),
                          );
                          if (imported == true) await _load();
                        },
                        icon: const Icon(Icons.content_paste),
                        label: const Text('Import plan'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_plans!.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No plans yet. Create one manually or import a formatted plan.',
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                for (final plan in _plans!) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x660F1215),
                          offset: Offset(5, 5),
                          blurRadius: 10,
                        ),
                        BoxShadow(
                          color: Color(0x1A53595F),
                          offset: Offset(-5, -5),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PlanDetailScreen(
                                      planId: plan['uuid'] as String,
                                      store: _store,
                                    ),
                                  ),
                                );
                                if (mounted) await _load();
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    plan['title'] as String,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  if ((plan['description'] as String)
                                      .isNotEmpty)
                                    Text(
                                      plan['description'] as String,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  if (plan['archived'] == 1)
                                    const Text('Archived'),
                                  if (plan['target_date'] != null)
                                    Text('Target ${plan['target_date']}'),
                                  Text(
                                    '${plan['completed_tasks']} / ${plan['total_tasks']} tasks · ${plan['total_tasks'] == 0 ? '0' : ((plan['completed_tasks'] as int) * 100 / (plan['total_tasks'] as int)).toStringAsFixed(1)}%',
                                  ),
                                  LinearProgressIndicator(
                                    color: const Color(0xFF4CAF50),
                                    backgroundColor: const Color(0xFF4B5258),
                                    value: plan['total_tasks'] == 0
                                        ? 0
                                        : (plan['completed_tasks'] as int) /
                                              (plan['total_tasks'] as int),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Plan options',
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            onSelected: (choice) async {
                              if (choice == 'rename') {
                                final title = await _titleDialog(
                                  'Rename plan',
                                  initial: plan['title'] as String,
                                );
                                if (title != null) {
                                  await _change(
                                    () => _store.update(
                                      'plans',
                                      plan['uuid'] as String,
                                      {'title': title},
                                    ),
                                  );
                                }
                              } else if (choice == 'archive') {
                                await _change(
                                  () => _store.update(
                                    'plans',
                                    plan['uuid'] as String,
                                    {'archived': plan['archived'] == 1 ? 0 : 1},
                                  ),
                                );
                              } else if (choice == 'delete') {
                                await _delete(plan);
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'rename',
                                child: Text('Rename'),
                              ),
                              PopupMenuItem(
                                value: 'archive',
                                child: Text(
                                  plan['archived'] == 1
                                      ? 'Unarchive'
                                      : 'Archive',
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
    );
  }
}
