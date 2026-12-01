import 'package:material_ui/material_ui.dart';

import '../services/plan_store.dart';
import '../widgets/app_shell.dart';

/// A read-only, ordered view of a plan. Dates label entries; undated work
/// remains in its track and phase instead of being hidden or given a fake date.
class PlanTimelineScreen extends StatelessWidget {
  const PlanTimelineScreen({
    super.key,
    required this.planId,
    required this.store,
  });

  final String planId;
  final PlanStore store;

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Plan timeline',
    selectedIndex: 5,
    allowBack: true,
    body: FutureBuilder<Map<String, List<Map<String, Object?>>>>(
      future: store.detail(planId),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Could not load the plan timeline.'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        final entries = <_TimelineEntry>[];
        for (final track in data['tracks']!) {
          entries.add(_TimelineEntry('Track', track, 0));
          for (final phase in data['phases']!.where(
            (p) => p['track_uuid'] == track['uuid'],
          )) {
            entries.add(_TimelineEntry('Phase', phase, 1));
            for (final task in data['tasks']!.where(
              (t) => t['phase_uuid'] == phase['uuid'],
            )) {
              entries.add(_TimelineEntry('Task', task, 2));
            }
          }
        }
        for (final milestone in data['milestones']!) {
          entries.add(_TimelineEntry('Milestone', milestone, 0));
        }
        final plan = data['plans']!.single;
        final theme = Theme.of(context);
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          itemCount: entries.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan['title'] as String,
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tracks, phases and tasks in plan order. Dates are shown where set.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (plan['target_date'] != null)
                      Text('Plan target: ${plan['target_date']}'),
                  ],
                ),
              );
            }
            final entry = entries[index - 1];
            final row = entry.row;
            final completed = row['completed'] == 1;
            final date = row['target_date'] as String?;
            final isTask = entry.kind == 'Task';
            return Stack(
              children: [
                Positioned(
                  left: 17,
                  top: 0,
                  bottom: 0,
                  child: Container(width: 2, color: theme.colorScheme.outline),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 36,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: Center(
                          child: Icon(
                            completed ? Icons.check_circle : Icons.circle,
                            size: entry.level == 0 ? 16 : 12,
                            color: completed
                                ? const Color(0xFF4CAF50)
                                : entry.level == 0
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          8 + entry.level * 12,
                          10,
                          0,
                          10,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.kind,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              row['title'] as String,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontSize: 18,
                                color: entry.kind == 'Track'
                                    ? const Color(0xFF64B5F6)
                                    : null,
                                decoration: completed
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            if (date != null)
                              Text(
                                '${isTask ? 'Finish by' : 'Target'}: $date',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontSize: 15,
                                ),
                              ),
                            if ((row['description'] as String? ?? '')
                                .isNotEmpty)
                              Text(
                                row['description'] as String,
                                style: theme.textTheme.bodyMedium,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    ),
  );
}

class _TimelineEntry {
  const _TimelineEntry(this.kind, this.row, this.level);
  final String kind;
  final Map<String, Object?> row;
  final int level;
}
