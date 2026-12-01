import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/backup_files.dart';
import '../services/backup_service.dart';
import '../services/app_database.dart';
import '../services/appearance_settings.dart';
import '../services/first_run_tour.dart';
import 'home_screen.dart';
import '../services/habit_database.dart';
import '../widgets/app_shell.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.onDataRestored,
    this.backupFiles,
    this.backupService,
  });

  final VoidCallback onDataRestored;
  final BackupFiles? backupFiles;
  final BackupService? backupService;
  static const routeName = '/settings';

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _nameController = TextEditingController();
  bool _sundayStart = false;
  double _panelOpacity = AppearanceSettings.defaultOpacity.toDouble();
  bool _loading = true;
  bool _savingName = false;
  bool _backupBusy = false;
  BackupFiles get _files => widget.backupFiles ?? BackupFiles();
  BackupService get _backup => widget.backupService ?? BackupService();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    await AppearanceSettings.instance.load();
    final values = await Future.wait([
      HabitDatabase.instance.isSundayStart(),
      HabitDatabase.instance.getUserName(),
    ]);
    if (!mounted) return;
    setState(() {
      _sundayStart = values[0] as bool;
      _nameController.text = values[1] as String;
      _panelOpacity = AppearanceSettings.instance.opacityPercent.value
          .toDouble();
      _loading = false;
    });
  }

  Future<void> _saveName() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    setState(() => _savingName = true);
    await HabitDatabase.instance.setUserName(name);
    if (!mounted) return;
    setState(() => _savingName = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Name updated')));
  }

  Future<void> _exportBackup() async {
    if (_backupBusy) return;
    final started = DateTime.now();
    setState(() => _backupBusy = true);
    try {
      final info = await PackageInfo.fromPlatform();
      final version = info.buildNumber.isEmpty
          ? info.version
          : '${info.version}+${info.buildNumber}';
      final data = await _backup.export(now: started, appVersion: version);
      final saved = await _files.save(
        Uint8List.fromList(data),
        'noti-${AppDatabase.dateKey(started)}.notibak',
      );
      if (mounted && saved) _message('Backup saved');
    } catch (error) {
      if (mounted) _message('Export failed: ${_errorText(error)}');
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      final data = await _files.pick();
      if (data == null || !mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Replace app data?'),
          content: const Text(
            'Importing replaces To-Dos, Calendar entries, sections, habits and portable settings. This cannot be undone. Export your current data first if you want to keep a copy.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Replace and import'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
      await _backup.restore(data);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Import complete'),
          content: const Text(
            'Your data has been restored. Return to Home to see the updated lists and settings.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Return home'),
            ),
          ],
        ),
      );
      if (mounted) widget.onDataRestored();
    } catch (error) {
      if (mounted) _message('Import failed: ${_errorText(error)}');
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  String _errorText(Object error) =>
      error is FormatException ? error.message : error.toString();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppShell(
      title: 'Settings',
      selectedIndex: -1,
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: ExpansionTile(
              leading: Icon(
                Icons.dark_mode_outlined,
                color: theme.colorScheme.primary,
              ),
              title: const Text('Appearance'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dark theme'),
                  subtitle: const Text('Always on'),
                  trailing: Icon(
                    Icons.check_circle,
                    color: theme.colorScheme.primary,
                  ),
                ),
                Row(
                  children: [
                    const Expanded(child: Text('Background opacity')),
                    Text('${_panelOpacity.round()}%'),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Cards, tasks and navigation. Text and symbols stay visible.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Slider(
                  value: _panelOpacity,
                  min: 0,
                  max: 100,
                  divisions: 100,
                  label: '${_panelOpacity.round()}%',
                  onChanged: _loading
                      ? null
                      : (value) {
                          setState(() => _panelOpacity = value.roundToDouble());
                          AppearanceSettings.instance.preview(value.round());
                        },
                  onChangeEnd: (value) async {
                    try {
                      await AppearanceSettings.instance.save(value.round());
                    } catch (_) {
                      await AppearanceSettings.instance.load();
                      if (!mounted) return;
                      setState(
                        () => _panelOpacity = AppearanceSettings
                            .instance
                            .opacityPercent
                            .value
                            .toDouble(),
                      );
                      _message('Could not save appearance setting');
                    }
                  },
                ),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [Text('0 · Clear'), Text('100 · Solid')],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ExpansionTile(
              leading: Icon(
                Icons.person_outline,
                color: theme.colorScheme.primary,
              ),
              title: const Text('Profile'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                TextField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _saveName(),
                  decoration: InputDecoration(
                    labelText: 'Name shown on Home',
                    labelStyle: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                    floatingLabelStyle: TextStyle(
                      color: theme.colorScheme.primary,
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _loading || _savingName ? null : _saveName,
                    child: Text(_savingName ? 'Saving' : 'Save name'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ExpansionTile(
              leading: Icon(
                Icons.checklist_rounded,
                color: theme.colorScheme.primary,
              ),
              title: const Text('Habits'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'First day of the week',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Sets the order of days in your habit tracker',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_loading)
                  const LinearProgressIndicator()
                else
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Monday')),
                      ButtonSegment(value: true, label: Text('Sunday')),
                    ],
                    selected: {_sundayStart},
                    onSelectionChanged: (values) async {
                      setState(() => _sundayStart = values.first);
                      await HabitDatabase.instance.setSundayStart(_sundayStart);
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(
                Icons.help_outline,
                color: theme.colorScheme.primary,
              ),
              title: const Text('Take the tour'),
              subtitle: const Text(
                'Explore Home, Habits, Todo, Calendar and Plans',
              ),
              onTap: () {
                FirstRunTour.instance.replay();
                Navigator.pushNamedAndRemoveUntil(
                  context,
                  HomeScreen.routeName,
                  (_) => false,
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ExpansionTile(
              leading: Icon(
                Icons.archive_outlined,
                color: theme.colorScheme.primary,
              ),
              title: const Text('Backup & restore'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Text(
                  'Save a portable copy, or replace your current app data from a .notibak file.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _backupBusy ? null : _exportBackup,
                        icon: const Icon(Icons.upload_file_outlined),
                        label: const Text('Export'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _backupBusy ? null : _importBackup,
                        icon: const Icon(Icons.download_outlined),
                        label: const Text('Import'),
                      ),
                    ),
                  ],
                ),
                if (_backupBusy)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
