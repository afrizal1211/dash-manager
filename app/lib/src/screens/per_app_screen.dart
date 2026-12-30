/// Per-app profiles: build, edit and apply control sets for one package.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller.dart';
import '../ui.dart';

const _appsChannel = MethodChannel('dash_manager/apps');

/// Read installed packages from Android, or an empty list on other platforms.
Future<List<AppInfo>> installedApps() async {
  try {
    final raw = await _appsChannel.invokeListMethod<Map<dynamic, dynamic>>(
      'list',
    );
    return (raw ?? const [])
        .map(
          (entry) => AppInfo(
            package: entry['package'] as String? ?? '',
            label: entry['label'] as String? ?? '',
          ),
        )
        .where((app) => app.package.isNotEmpty)
        .toList();
  } on PlatformException {
    return const [];
  } on MissingPluginException {
    return const [];
  }
}

@immutable
class AppInfo {
  const AppInfo({required this.package, required this.label});

  final String package;
  final String label;
}

class PerAppScreen extends StatelessWidget {
  const PerAppScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) {
        final entries = controller.profiles.entries.toList();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (controller.error != null) ...[
              ErrorBanner(message: controller.error!),
              const SizedBox(height: 12),
            ],
            SurfaceCard(
              title: 'Foreground app',
              subtitle: 'Enabled via Accessibility service in Android settings',
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      controller.activeApp ?? 'none',
                      style: const TextStyle(color: DashColors.text),
                    ),
                  ),
                  TextButton(
                    onPressed: controller.busy || controller.activeApp == null
                        ? null
                        : () => controller.foregroundApp(controller.activeApp!),
                    child: const Text('Reapply'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  'Profiles (${entries.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: controller.busy
                      ? null
                      : () => _openEditor(context, controller, null),
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (entries.isEmpty)
              const SurfaceCard(
                title: 'No profiles yet',
                subtitle: 'Add one to customise controls for a specific app',
                child: SizedBox(height: 20),
              )
            else
              for (final entry in entries) ...[
                _ProfileTile(
                  package: entry.key,
                  data: AppProfileData.fromJson(
                    (entry.value as Map<String, dynamic>?) ?? const {},
                  ),
                  active: controller.activeApp == entry.key,
                  busy: controller.busy,
                  onToggle: (enabled) => controller.saveProfile(
                    entry.key,
                    AppProfileData.fromJson(
                      (entry.value as Map<String, dynamic>?) ?? const {},
                    ).copyWithEnabled(enabled),
                  ),
                  onEdit: () => _openEditor(context, controller, entry.key),
                  onApply: () => controller.foregroundApp(entry.key),
                  onDelete: () => controller.clearProfile(entry.key),
                ),
                const SizedBox(height: 10),
              ],
          ],
        );
      },
    );
  }
}

extension on AppProfileData {
  AppProfileData copyWithEnabled(bool value) => AppProfileData(
    enabled: value,
    gpu: gpu,
    gpuRange: gpuRange,
    gpuGovernor: gpuGovernor,
    cpu7Governor: cpu7Governor,
    cpu7Range: cpu7Range,
    cpuOnline: cpuOnline,
    ufsScheduler: ufsScheduler,
    brightness: brightness,
    swappiness: swappiness,
  );
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.package,
    required this.data,
    required this.active,
    required this.busy,
    required this.onToggle,
    required this.onEdit,
    required this.onApply,
    required this.onDelete,
  });

  final String package;
  final AppProfileData data;
  final bool active;
  final bool busy;
  final void Function(bool) onToggle;
  final VoidCallback onEdit;
  final VoidCallback onApply;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final controls = <String>[
      if (data.gpu != null) 'GPU ${data.gpu}',
      if (data.gpuRange != null) 'GPU range',
      if (data.gpuGovernor != null) 'GPU ${data.gpuGovernor}',
      if (data.cpu7Governor != null) data.cpu7Governor!,
      if (data.cpu7Range != null) 'CPU range',
      if (data.cpuOnline != null) 'Cores ${data.cpuOnline!.join(',')}',
      if (data.ufsScheduler != null) 'UFS ${data.ufsScheduler}',
      if (data.brightness != null) 'Brightness ${data.brightness}',
      if (data.swappiness != null) 'Swappiness ${data.swappiness}',
    ];
    return SurfaceCard(
      title: package,
      subtitle: controls.isEmpty ? 'No controls set' : controls.join(' · '),
      trailing: Switch(value: data.enabled, onChanged: busy ? null : onToggle),
      child: Row(
        children: [
          if (active)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: DashColors.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'ACTIVE',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: DashColors.accent,
                ),
              ),
            ),
          const Spacer(),
          if (!active)
            TextButton.icon(
              onPressed: busy ? null : onApply,
              icon: const Icon(Icons.play_arrow_outlined),
              label: const Text('Apply'),
            ),
          TextButton.icon(
            onPressed: busy ? null : onEdit,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit'),
          ),
          IconButton(
            tooltip: 'Remove profile',
            onPressed: busy ? null : onDelete,
            icon: const Icon(Icons.delete_outline, color: DashColors.danger),
          ),
        ],
      ),
    );
  }
}

Future<void> _openEditor(
  BuildContext context,
  DashController controller,
  String? package,
) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => _ProfileEditor(
      controller: controller,
      initialPackage: package,
      initial: package == null
          ? const AppProfileData()
          : AppProfileData.fromJson(
              (controller.profiles[package] as Map<String, dynamic>?) ??
                  const {},
            ),
    ),
  );
  if (saved == true && context.mounted) {
    await controller.refresh();
  }
}

class _ProfileEditor extends StatefulWidget {
  const _ProfileEditor({
    required this.controller,
    required this.initialPackage,
    required this.initial,
  });

  final DashController controller;
  final String? initialPackage;
  final AppProfileData initial;

  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  final _package = TextEditingController();
  late bool _enabled;
  late bool _useGpu;
  late int _gpu;
  late bool _useGpuRange;
  late int _gpuMin;
  late int _gpuMax;
  late bool _useGpuGovernor;
  late String _gpuGovernor;
  late bool _useCpuGovernor;
  late String _cpuGovernor;
  late bool _useCpuRange;
  late int _cpuMin;
  late int _cpuMax;
  late bool _useCpuOnline;
  late List<int> _cpuOnline;
  late bool _useUfsScheduler;
  late String _ufsScheduler;
  late bool _useBrightness;
  late int _brightness;
  late bool _useSwappiness;
  late int _swappiness;
  String? _validation;

  @override
  void initState() {
    super.initState();
    _package.text = widget.initialPackage ?? '';
    final data = widget.initial;
    _enabled = data.enabled;
    _useGpu = data.gpu != null;
    _gpu = data.gpu ?? 2;
    _useGpuRange = data.gpuRange != null;
    _gpuMin = data.gpuRange?.first ?? 338;
    _gpuMax = data.gpuRange?.last ?? 1612;
    _useGpuGovernor = data.gpuGovernor != null;
    _gpuGovernor = data.gpuGovernor ?? 'performance';
    _useCpuGovernor = data.cpu7Governor != null;
    _cpuGovernor = data.cpu7Governor ?? 'performance';
    _useCpuRange = data.cpu7Range != null;
    _cpuMin = data.cpu7Range?.first ?? 798;
    _cpuMax = data.cpu7Range?.last ?? 3730;
    _useCpuOnline = data.cpuOnline != null;
    _cpuOnline = data.cpuOnline ?? const [1, 2, 3, 4, 5, 6, 7];
    _useUfsScheduler = data.ufsScheduler != null;
    _ufsScheduler = data.ufsScheduler ?? 'none';
    _useBrightness = data.brightness != null;
    _brightness = data.brightness ?? 128;
    _useSwappiness = data.swappiness != null;
    _swappiness = data.swappiness ?? 100;
  }

  @override
  void dispose() {
    _package.dispose();
    super.dispose();
  }

  Future<void> _pickApp() async {
    final apps = await installedApps();
    if (!mounted) return;
    final picked = await showSearch<AppInfo?>(
      context: context,
      delegate: _AppSearchDelegate(apps),
    );
    if (picked != null) {
      setState(() => _package.text = picked.package);
    }
  }

  Future<void> _save() async {
    final name = _package.text.trim();
    if (name.isEmpty || name.contains(RegExp(r'\s'))) {
      setState(() => _validation = 'Enter a package name with no spaces');
      return;
    }
    if (_useGpu && _useGpuRange) {
      setState(
        () => _validation = 'GPU profile and GPU range cannot both be set',
      );
      return;
    }
    final profile = AppProfileData(
      enabled: _enabled,
      gpu: _useGpu ? _gpu : null,
      gpuRange: _useGpuRange
          ? [_gpuMin * 1_000_000, _gpuMax * 1_000_000]
          : null,
      gpuGovernor: _useGpuGovernor ? _gpuGovernor : null,
      cpu7Governor: _useCpuGovernor ? _cpuGovernor : null,
      cpu7Range: _useCpuRange ? [_cpuMin * 1000, _cpuMax * 1000] : null,
      cpuOnline: _useCpuOnline ? _cpuOnline : null,
      ufsScheduler: _useUfsScheduler ? _ufsScheduler : null,
      brightness: _useBrightness ? _brightness : null,
      swappiness: _useSwappiness ? _swappiness : null,
    );
    final ok = await widget.controller.saveProfile(name, profile);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _validation = widget.controller.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final governors =
        ((widget.controller.cpu['clusters'] as Map<String, dynamic>?)?['7']
                as Map<String, dynamic>?)?['governors']
            as List? ??
        const ['sugov_ext', 'performance', 'powersave'];
    final gpuGovernors = widget.controller.gpuGovernors.isEmpty
        ? const ['simple_ondemand', 'performance', 'powersave']
        : widget.controller.gpuGovernors;
    final ufsSchedulers = widget.controller.ufsChoices.isEmpty
        ? const ['none', 'mq-deadline', 'kyber', 'bfq']
        : widget.controller.ufsChoices;

    return AlertDialog(
      backgroundColor: DashColors.surface,
      title: Text(
        widget.initialPackage == null
            ? 'New per-app profile'
            : 'Edit ${widget.initialPackage}',
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _package,
                enabled: widget.initialPackage == null,
                decoration: const InputDecoration(
                  labelText: 'Package',
                  hintText: 'com.example.game',
                ),
              ),
              if (widget.initialPackage == null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _pickApp,
                    icon: const Icon(Icons.apps_outlined),
                    label: const Text('Choose installed app'),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Enable profile'),
                value: _enabled,
                onChanged: (value) => setState(() => _enabled = value),
              ),
              const Divider(color: DashColors.line),
              _ToggleSlider(
                title: 'GPU profile',
                enabled: _useGpu,
                onToggle: (value) => setState(() {
                  _useGpu = value;
                  if (value) _useGpuRange = false;
                }),
                value: _gpu.toDouble(),
                min: 0,
                max: 3,
                label: 'Profile $_gpu',
                onChanged: (value) => setState(() => _gpu = value.toInt()),
              ),
              _ToggleSlider(
                title: 'GPU range (MHz)',
                enabled: _useGpuRange,
                onToggle: (value) => setState(() {
                  _useGpuRange = value;
                  if (value) _useGpu = false;
                }),
                value: _gpuMax.toDouble(),
                min: 338,
                max: 1612,
                label: '$_gpuMin - $_gpuMax MHz',
                onChanged: (value) => setState(
                  () => _gpuMax = value.toInt().clamp(_gpuMin, 1612),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('GPU governor'),
                value: _useGpuGovernor,
                onChanged: (value) => setState(() => _useGpuGovernor = value),
              ),
              if (_useGpuGovernor)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final value in gpuGovernors)
                      ChoiceChip(
                        label: Text(value),
                        selected: _gpuGovernor == value,
                        onSelected: (_) => setState(() => _gpuGovernor = value),
                      ),
                  ],
                ),
              const Divider(color: DashColors.line),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('CPU policy7 governor'),
                value: _useCpuGovernor,
                onChanged: (value) => setState(() => _useCpuGovernor = value),
              ),
              if (_useCpuGovernor)
                DropdownButtonFormField<String>(
                  initialValue: _cpuGovernor,
                  items: [
                    for (final value in governors)
                      DropdownMenuItem(
                        value: value.toString(),
                        child: Text(value.toString()),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _cpuGovernor = value ?? _cpuGovernor),
                ),
              _ToggleSlider(
                title: 'CPU policy7 max (MHz)',
                enabled: _useCpuRange,
                onToggle: (value) => setState(() => _useCpuRange = value),
                value: _cpuMax.toDouble(),
                min: 798,
                max: 3730,
                label: '$_cpuMin - $_cpuMax MHz',
                onChanged: (value) => setState(
                  () => _cpuMax = value.toInt().clamp(_cpuMin, 3730),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('CPU cores online'),
                value: _useCpuOnline,
                onChanged: (value) => setState(() => _useCpuOnline = value),
              ),
              if (_useCpuOnline)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var core = 1; core <= 7; core++)
                      FilterChip(
                        label: Text('cpu$core'),
                        selected: _cpuOnline.contains(core),
                        onSelected:
                            !_cpuOnline.contains(core) ||
                                canTakeCoreOffline(_cpuOnline, core)
                            ? (selected) => setState(() {
                                final next = [..._cpuOnline];
                                if (selected) {
                                  next.add(core);
                                } else {
                                  next.remove(core);
                                }
                                next.sort();
                                _cpuOnline = next;
                              })
                            : null,
                      ),
                  ],
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('UFS I/O scheduler'),
                value: _useUfsScheduler,
                onChanged: (value) => setState(() => _useUfsScheduler = value),
              ),
              if (_useUfsScheduler)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final value in ufsSchedulers)
                      ChoiceChip(
                        label: Text(value),
                        selected: _ufsScheduler == value,
                        onSelected: (_) =>
                            setState(() => _ufsScheduler = value),
                      ),
                  ],
                ),
              const Divider(color: DashColors.line),
              _ToggleSlider(
                title: 'Brightness',
                enabled: _useBrightness,
                onToggle: (value) => setState(() => _useBrightness = value),
                value: _brightness.toDouble(),
                min: 1,
                max: 255,
                label: '$_brightness / 255',
                onChanged: (value) =>
                    setState(() => _brightness = value.toInt()),
              ),
              _ToggleSlider(
                title: 'Swappiness',
                enabled: _useSwappiness,
                onToggle: (value) => setState(() => _useSwappiness = value),
                value: _swappiness.toDouble(),
                min: 0,
                max: 200,
                label: '$_swappiness',
                onChanged: (value) =>
                    setState(() => _swappiness = value.toInt()),
              ),
              if (_validation != null) ...[
                const SizedBox(height: 12),
                ErrorBanner(message: _validation!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: widget.controller.busy ? null : _save,
          child: const Text('Save & apply'),
        ),
      ],
    );
  }
}

class _ToggleSlider extends StatelessWidget {
  const _ToggleSlider({
    required this.title,
    required this.enabled,
    required this.onToggle,
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.onChanged,
  });

  final String title;
  final bool enabled;
  final void Function(bool) onToggle;
  final double value;
  final double min;
  final double max;
  final String label;
  final void Function(double) onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          value: enabled,
          onChanged: onToggle,
        ),
        if (enabled)
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: (max - min).toInt(),
            label: label,
            onChanged: onChanged,
          ),
        if (enabled) Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _AppSearchDelegate extends SearchDelegate<AppInfo?> {
  _AppSearchDelegate(this.apps);

  final List<AppInfo> apps;

  @override
  ThemeData appBarTheme(BuildContext context) => Theme.of(context);

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(onPressed: () => query = '', icon: const Icon(Icons.clear)),
  ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    onPressed: () => close(context, null),
    icon: const Icon(Icons.arrow_back),
  );

  List<AppInfo> get _matches {
    final needle = query.toLowerCase();
    return apps
        .where(
          (app) =>
              app.label.toLowerCase().contains(needle) ||
              app.package.toLowerCase().contains(needle),
        )
        .take(100)
        .toList();
  }

  @override
  Widget buildResults(BuildContext context) => _buildList();

  @override
  Widget buildSuggestions(BuildContext context) => _buildList();

  Widget _buildList() {
    final matches = _matches;
    return ListView.builder(
      itemCount: matches.length,
      itemBuilder: (context, index) {
        final app = matches[index];
        return ListTile(
          title: Text(app.label),
          subtitle: Text(app.package),
          onTap: () => close(context, app),
        );
      },
    );
  }
}
