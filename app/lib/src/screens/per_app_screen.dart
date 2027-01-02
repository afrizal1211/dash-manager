/// Per-app profiles: build, edit and apply control sets for one package.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller.dart';
import '../ui.dart';
import 'app_identity.dart';
import 'foreground_access_card.dart';
import 'profile_frequency_preset.dart';
import 'tuning_screen.dart';
import 'touch_screen.dart';

const _appsChannel = MethodChannel('dash_manager/apps');
const _chargeProfiles = [0, 25, 33, 65, 85, 90];
const _bypassThresholds = [0, 20, 40, 80, 90];
const _colorLabels = {-1: 'ROM', 0: 'Original PRO', 1: 'Vivid', 2: 'Saturated'};
const _tempLabels = {-1: 'ROM', 1: 'Cool', 2: 'Neutral', 3: 'Warm'};

/// Read installed packages from Android. Failures are presented by the picker.
Future<List<AppInfo>> installedApps() async {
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
}

@immutable
class AppInfo {
  const AppInfo({required this.package, required this.label});

  final String package;
  final String label;
}

class PerAppScreen extends StatefulWidget {
  const PerAppScreen({super.key});

  @override
  State<PerAppScreen> createState() => _PerAppScreenState();
}

class _PerAppScreenState extends State<PerAppScreen> {
  final _search = TextEditingController();
  bool _enabledFirst = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScreenList(
      builder: (context, controller) {
        final query = _search.text.trim().toLowerCase();
        final entries =
            controller.profiles.entries
                .where((entry) => entry.key.toLowerCase().contains(query))
                .toList()
              ..sort((a, b) {
                if (_enabledFirst) {
                  final aEnabled =
                      (a.value as Map<String, dynamic>?)?['enabled'] != false;
                  final bEnabled =
                      (b.value as Map<String, dynamic>?)?['enabled'] != false;
                  if (aEnabled != bEnabled) return aEnabled ? -1 : 1;
                }
                return a.key.compareTo(b.key);
              });
        final palette = DashPalette.of(context);
        return [
          const SectionHeader(title: 'CONTEXT'),
          const ForegroundAccessCard(),
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'Foreground app',
            subtitle:
                'Enabled profiles activate automatically when their app opens. Requires Accessibility and a running daemon.',
            leading: const Icon(Icons.apps_outlined),
            trailing: controller.foregroundPackage == null
                ? null
                : StatusPill(
                    label: 'DETECTED',
                    icon: Icons.play_arrow_outlined,
                    color: palette.accent,
                  ),
            child: Row(
              children: [
                Expanded(
                  child: controller.foregroundPackage == null
                      ? Text(
                          'No app detected yet',
                          style: TextStyle(color: palette.muted),
                        )
                      : AppIdentity(
                          package: controller.foregroundPackage!,
                          builder: (context, label, icon) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: icon,
                            title: Text(label),
                            subtitle: label == controller.foregroundPackage
                                ? null
                                : Text(controller.foregroundPackage!),
                          ),
                        ),
                ),
                TextButton.icon(
                  onPressed: controller.busy || controller.activeApp == null
                      ? null
                      : () => controller.foregroundApp(controller.activeApp!),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Reapply'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (controller.presets.isNotEmpty) ...[
            SectionHeader(
              title: 'Global presets (${controller.presets.length})',
            ),
            for (final entry in controller.presets.entries) ...[
              _PresetTile(
                name: entry.key,
                data: AppProfileData.fromJson(
                  (entry.value as Map<String, dynamic>?) ?? const {},
                ),
                busy: controller.busy,
                onApply: () =>
                    _previewGlobalPreset(context, controller, entry.key),
                onDelete: () => controller.deletePreset(entry.key),
              ),
              const SizedBox(height: 10),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: controller.busy
                    ? null
                    : controller.releasePresetControls,
                icon: const Icon(Icons.restore),
                label: const Text('Release preset controls'),
              ),
            ),
            const SizedBox(height: 12),
          ],
          SectionHeader(
            title: query.isEmpty
                ? 'Profiles (${entries.length})'
                : 'Profiles (${entries.length}/${controller.profiles.length})',
          ),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: controller.busy
                      ? null
                      : () => _openEditor(context, controller, null),
                  icon: const Icon(Icons.add),
                  label: const Text('Add'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Import profiles',
                onPressed: controller.busy || !controller.connected
                    ? null
                    : () => _openImport(context, controller),
                icon: const Icon(Icons.file_download_outlined),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Export profiles',
                onPressed:
                    controller.busy ||
                        !controller.connected ||
                        (controller.profiles.isEmpty &&
                            controller.presets.isEmpty)
                    ? null
                    : () => _openExport(context, controller),
                icon: const Icon(Icons.file_upload_outlined),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (controller.profiles.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Search profiles',
                      hintText: 'Package name',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear profile search',
                              onPressed: () => setState(_search.clear),
                              icon: const Icon(Icons.clear),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<bool>(
                  tooltip: 'Sort profiles',
                  icon: const Icon(Icons.sort),
                  onSelected: (value) => setState(() => _enabledFirst = value),
                  itemBuilder: (context) => [
                    CheckedPopupMenuItem(
                      value: false,
                      checked: !_enabledFirst,
                      child: const Text('Package A–Z'),
                    ),
                    CheckedPopupMenuItem(
                      value: true,
                      checked: _enabledFirst,
                      child: const Text('Enabled first'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (controller.profiles.isEmpty)
            const SurfaceCard(
              title: 'No profiles yet',
              subtitle: 'Add one to customise controls for a specific app',
              leading: Icon(Icons.apps_outlined),
              child: SizedBox(height: 4),
            )
          else if (entries.isEmpty)
            const SurfaceCard(
              title: 'No matching profiles',
              subtitle: 'Try another package name or clear the search',
              leading: Icon(Icons.search_off),
              child: SizedBox(height: 4),
            )
          else
            for (final entry in entries) ...[
              _ProfileTile(
                key: ValueKey(entry.key),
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
                onDuplicate: () => _openEditor(
                  context,
                  controller,
                  null,
                  duplicateFrom: entry.key,
                ),
                onApply: () => controller.foregroundApp(entry.key),
                onDelete: () => controller.clearProfile(entry.key),
              ),
              const SizedBox(height: 10),
            ],
        ];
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
    cpu: cpu,
    cpuOnline: cpuOnline,
    ufsScheduler: ufsScheduler,
    brightness: brightness,
    swappiness: swappiness,
    charging: charging,
    bypass: bypass,
    touch: touch,
    displayColor: displayColor,
    displayTemp: displayTemp,
    sunlight: sunlight,
    silky: silky,
    video: video,
    dolby: dolby,
    displayExpert: displayExpert,
    resolution: resolution,
    zram: zram,
    memoryDvfs: memoryDvfs,
    refresh: refresh,
    fpsgo: fpsgo,
    chargeLimit: chargeLimit,
  );
}

/// Short human labels for the controls a profile carries.
String _mhz(int hz) {
  final mhz = hz / 1000000;
  return mhz == mhz.roundToDouble()
      ? mhz.toStringAsFixed(0)
      : mhz.toStringAsFixed(1);
}

List<String> _controlSummary(AppProfileData data) => [
  if (data.gpu != null) 'GPU ${data.gpu}',
  if (data.gpuRange case final range?)
    'GPU ${_mhz(range.first)}-${_mhz(range.last)} MHz',
  if (data.gpuGovernor != null) 'GPU ${data.gpuGovernor}',
  for (final MapEntry(key: policy, value: cluster) in data.cpu.entries) ...[
    if (cluster.governor != null) 'cpu$policy ${cluster.governor}',
    if (cluster.range case final range?)
      'cpu$policy ${_mhz(range.first * 1000)}-${_mhz(range.last * 1000)} MHz',
  ],
  if (data.cpuOnline != null) 'Cores ${data.cpuOnline!.join(',')}',
  if (data.ufsScheduler != null) 'UFS ${data.ufsScheduler}',
  if (data.brightness != null) 'Brightness ${data.brightness}',
  if (data.swappiness != null) 'Swappiness ${data.swappiness}',
  if (data.charging != null) 'Charge ${data.charging}',
  if (data.bypass != null)
    data.bypass!.enabled ? 'Bypass ${data.bypass!.threshold}%' : 'Bypass off',
  if (data.touch != null) 'Touch ${data.touch} Hz',
  if (data.memoryDvfs != null)
    'DDR ${data.memoryDvfs!.first ~/ 1000000}-${data.memoryDvfs!.last ~/ 1000000} MHz',
  if (data.refresh != null) 'Refresh ${data.refresh} Hz',
  if (data.fpsgo != null) 'FPSGO ${data.fpsgo! ? 'on' : 'off'}',
  if (data.chargeLimit != null)
    data.chargeLimit == 0
        ? 'Charge limit off'
        : 'Charge limit ${data.chargeLimit}%',
];

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.name,
    required this.data,
    required this.busy,
    required this.onApply,
    required this.onDelete,
  });

  final String name;
  final AppProfileData data;
  final bool busy;
  final VoidCallback onApply;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final controls = _controlSummary(data);
    final palette = DashPalette.of(context);
    return SurfaceCard(
      title: name,
      subtitle: controls.isEmpty ? 'No controls set' : controls.join(' · '),
      leading: const Icon(Icons.tune),
      child: Row(
        children: [
          Expanded(
            child: TextButton.icon(
              onPressed: busy ? null : onApply,
              icon: const Icon(Icons.preview_outlined, size: 18),
              label: const Text('Preview'),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Remove preset',
            onPressed: busy ? null : onDelete,
            icon: Icon(Icons.delete_outline, color: palette.danger),
          ),
        ],
      ),
    );
  }
}

Future<void> _previewGlobalPreset(
  BuildContext context,
  DashController controller,
  String name,
) async {
  final stored = controller.presets[name] as Map<String, dynamic>?;
  if (stored == null) return;
  final document = jsonEncode(stored);
  final controls = _controlSummary(AppProfileData.fromJson(stored));
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('$name preset preview'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Apply these saved settings globally now. This does not assign a per-app profile. The daemon validates supported operations.',
          ),
          const SizedBox(height: 12),
          for (final control in controls) Text(control),
          ExpansionTile(
            title: const Text('All saved settings'),
            children: [
              SelectableText(
                const JsonEncoder.withIndent('  ').convert(stored),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Apply globally'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted || controller.busy) return;
  if (jsonEncode(controller.presets[name]) != document) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Preset changed. Preview it again before applying.'),
      ),
    );
    return;
  }
  await controller.applyPreset(name);
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    super.key,
    required this.package,
    required this.data,
    required this.active,
    required this.busy,
    required this.onToggle,
    required this.onEdit,
    required this.onDuplicate,
    required this.onApply,
    required this.onDelete,
  });

  final String package;
  final AppProfileData data;
  final bool active;
  final bool busy;
  final void Function(bool) onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onApply;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final controls = _controlSummary(data);
    return AppIdentity(
      package: package,
      builder: (context, label, icon) => SurfaceCard(
        title: label,
        subtitle: [
          if (label != package) package,
          controls.isEmpty ? 'No controls set' : controls.join(' · '),
        ].join('\n'),
        leading: icon,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (active)
              StatusPill(
                label: 'ACTIVE',
                icon: Icons.play_arrow_outlined,
                color: palette.accent,
              ),
            const SizedBox(width: 8),
            Switch(value: data.enabled, onChanged: busy ? null : onToggle),
          ],
        ),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!active)
              FilledButton.tonalIcon(
                onPressed: busy ? null : onApply,
                icon: const Icon(Icons.play_arrow_outlined, size: 18),
                label: const Text('Apply now'),
              )
            else
              Text(
                'Controls are applied to this app',
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
            TextButton.icon(
              onPressed: busy ? null : onEdit,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
            IconButton.filledTonal(
              tooltip: 'Duplicate profile',
              onPressed: busy ? null : onDuplicate,
              icon: const Icon(Icons.copy_outlined),
            ),
            IconButton.filledTonal(
              tooltip: 'Remove profile',
              onPressed: busy ? null : onDelete,
              icon: Icon(Icons.delete_outline, color: palette.danger),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _openEditor(
  BuildContext context,
  DashController controller,
  String? package, {
  String? duplicateFrom,
}) async {
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (context) => _ProfileEditor(
        controller: controller,
        initialPackage: package,
        duplicateFrom: duplicateFrom,
        initial: package == null && duplicateFrom == null
            ? const AppProfileData()
            : AppProfileData.fromJson(
                (controller.profiles[package ?? duplicateFrom]
                        as Map<String, dynamic>?) ??
                    const {},
              ),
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
    this.duplicateFrom,
  });

  final DashController controller;
  final String? initialPackage;
  final AppProfileData initial;
  final String? duplicateFrom;

  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  final _package = TextEditingController();
  late bool _enabled;
  late bool _useGpu;
  late int _gpu;
  late bool _useGpuRange;
  late int _gpuMinHz;
  late int _gpuMaxHz;
  late bool _useGpuGovernor;
  late String _gpuGovernor;
  final _useCpuGovernor = <int, bool>{};
  final _cpuGovernor = <int, String>{};
  final _useCpuRange = <int, bool>{};
  final _cpuMinKHz = <int, int>{};
  final _cpuMaxKHz = <int, int>{};
  late bool _useCpuOnline;
  late List<int> _cpuOnline;
  late bool _useUfsScheduler;
  late String _ufsScheduler;
  late bool _useBrightness;
  late int _brightness;
  late bool _useSwappiness;
  late int _swappiness;
  late bool _useCharging;
  late int _charging;
  late bool _useBypass;
  late bool _bypassEnabled;
  late int _bypassThreshold;
  late bool _useTouch;
  late int _touch;
  late bool _useDisplayColor;
  late int _displayColor;
  late bool _useDisplayTemp;
  late int _displayTemp;
  late bool _useSunlight;
  late bool _sunlight;
  late bool _useSilky;
  late bool _silky;
  late bool _useVideo;
  late bool _video;
  late bool _useDolby;
  late bool _dolby;
  late bool _useMemoryDvfs;
  late int _memoryMin;
  late int _memoryMax;
  late bool _useRefresh;
  late int _refresh;
  late bool _useFpsgo;
  late bool _fpsgo;
  late bool _useChargeLimit;
  late int _chargeLimit;
  String? _validation;
  bool _loadingApps = false;

  @override
  void initState() {
    super.initState();
    _package.text = widget.initialPackage ?? '';
    final data = widget.initial;
    _enabled = data.enabled;
    _useGpu = data.gpu != null;
    _gpu = data.gpu ?? 2;
    final gpuSteps = _gpuSteps();
    _useGpuRange = data.gpuRange != null;
    _gpuMinHz = data.gpuRange?.first ?? gpuSteps.firstOrNull ?? 0;
    _gpuMaxHz = data.gpuRange?.last ?? gpuSteps.lastOrNull ?? 0;
    _useGpuGovernor = data.gpuGovernor != null;
    final gpuGovernors = widget.controller.gpuGovernors;
    _gpuGovernor =
        data.gpuGovernor ??
        (gpuGovernors.contains('performance')
            ? 'performance'
            : gpuGovernors.firstOrNull ?? '');
    for (final policy in widget.controller.cpuPolicies) {
      final cluster = data.cpu[policy.toString()];
      final steps = _cpuSteps(policy);
      _useCpuGovernor[policy] = cluster?.governor != null;
      final governors = _cpuGovernors(policy);
      _cpuGovernor[policy] =
          cluster?.governor ??
          (governors.contains('performance')
              ? 'performance'
              : governors.firstOrNull ?? '');
      _useCpuRange[policy] = cluster?.range != null;
      _cpuMinKHz[policy] = cluster?.range?.first ?? steps.firstOrNull ?? 0;
      _cpuMaxKHz[policy] = cluster?.range?.last ?? steps.lastOrNull ?? 0;
    }
    _useCpuOnline = data.cpuOnline != null;
    _cpuOnline =
        data.cpuOnline ??
        [
          for (final core in _cpuOnlineChoices())
            if (widget.controller.coresOnline[core - 1]) core,
        ];
    _useUfsScheduler = data.ufsScheduler != null;
    final schedulers = widget.controller.ufsChoices;
    _ufsScheduler =
        data.ufsScheduler ??
        (schedulers.contains('none') ? 'none' : schedulers.firstOrNull ?? '');
    _useBrightness = data.brightness != null;
    _brightness = data.brightness ?? widget.controller.brightness ?? 0;
    _useSwappiness = data.swappiness != null;
    _swappiness = data.swappiness ?? widget.controller.swappiness ?? 0;
    _useCharging = data.charging != null;
    _charging = data.charging ?? 90;
    _useBypass = data.bypass != null;
    _bypassEnabled = data.bypass?.enabled ?? false;
    _bypassThreshold = data.bypass?.threshold ?? 80;
    _useTouch = data.touch != null;
    _touch = data.touch ?? _touchRates().firstOrNull ?? 0;
    _useDisplayColor = data.displayColor != null;
    final colorModes = _displayModes('colorModes');
    _displayColor =
        data.displayColor ??
        (colorModes.contains(0) ? 0 : colorModes.firstOrNull ?? 0);
    _useDisplayTemp = data.displayTemp != null;
    final temperatures = _displayModes('temperatures');
    _displayTemp =
        data.displayTemp ??
        (temperatures.contains(2) ? 2 : temperatures.firstOrNull ?? 2);
    _useSunlight = data.sunlight != null;
    _sunlight = data.sunlight ?? false;
    _useSilky = data.silky != null;
    _silky = data.silky ?? false;
    _useVideo = data.video != null;
    _video = data.video ?? false;
    _useDolby = data.dolby != null;
    _dolby = data.dolby ?? false;
    _useMemoryDvfs = data.memoryDvfs != null;
    final memorySteps = frequencySteps(widget.controller.memoryDvfsSteps);
    _memoryMin = data.memoryDvfs?.first ?? memorySteps.firstOrNull ?? 0;
    _memoryMax = data.memoryDvfs?.last ?? memorySteps.lastOrNull ?? 0;
    _useRefresh = data.refresh != null;
    _refresh = data.refresh ?? _refreshRates().lastOrNull ?? 0;
    _useFpsgo = data.fpsgo != null;
    _fpsgo = data.fpsgo ?? widget.controller.fpsgo == 1;
    _useChargeLimit = data.chargeLimit != null;
    _chargeLimit = data.chargeLimit ?? 80;
  }

  @override
  void dispose() {
    _package.dispose();
    super.dispose();
  }

  /// Only operating points published by the kernel, in ascending hertz.
  List<int> _gpuSteps() => frequencySteps(widget.controller.gpuLadder);

  /// One CPU cluster's published operating points in ascending kHz.
  List<int> _cpuSteps(int policy) =>
      frequencySteps(widget.controller.clusterFrequencies(policy));

  List<String> _cpuGovernors(int policy) =>
      (widget.controller.cluster(policy)['governors'] as List?)
          ?.map((value) => value.toString())
          .toList() ??
      const [];

  /// The governor and range editor for one CPU cluster.
  List<Widget> _cpuClusterControls(int policy) {
    final governors = _cpuGovernors(policy);
    final steps = _cpuSteps(policy);
    final governor = _cpuGovernor[policy] ?? '';
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('CPU policy$policy governor'),
        subtitle: governors.isEmpty
            ? const Text('Governor choices unavailable from kernel')
            : _useCpuGovernor[policy] == true && !governors.contains(governor)
            ? Text('Saved governor unavailable: $governor')
            : null,
        value: _useCpuGovernor[policy] ?? false,
        onChanged: governors.isEmpty && _useCpuGovernor[policy] != true
            ? null
            : (value) => setState(() {
                _useCpuGovernor[policy] = value;
                if (value && !governors.contains(governor)) {
                  _cpuGovernor[policy] = governors.first;
                }
              }),
      ),
      if (_useCpuGovernor[policy] == true && governors.isNotEmpty)
        DropdownButtonFormField<String>(
          initialValue: governors.contains(governor) ? governor : null,
          hint: const Text('Choose supported governor'),
          items: [
            for (final value in governors)
              DropdownMenuItem(value: value, child: Text(value)),
          ],
          onChanged: (value) => setState(
            () => _cpuGovernor[policy] = value ?? _cpuGovernor[policy] ?? '',
          ),
        ),
      FrequencyRangeField(
        title: 'CPU policy$policy range',
        subtitle: '${steps.length} kernel steps',
        enabled: _useCpuRange[policy] ?? false,
        stepsHz: steps,
        minHz: _cpuMinKHz[policy] ?? steps.firstOrNull ?? 0,
        maxHz: _cpuMaxKHz[policy] ?? steps.lastOrNull ?? 0,
        unitDivisor: 1000,
        onToggle: (value) => setState(() {
          _useCpuRange[policy] = value;
          if (value) {
            _cpuMinKHz[policy] = steps.first;
            _cpuMaxKHz[policy] = steps.last;
          }
        }),
        onChanged: (min, max) => setState(() {
          _cpuMinKHz[policy] = min;
          _cpuMaxKHz[policy] = max;
        }),
      ),
    ];
  }

  Future<void> _pickApp() async {
    setState(() {
      _loadingApps = true;
      _validation = null;
    });
    try {
      final apps = await installedApps();
      if (!mounted) return;
      final picked = await showSearch<AppInfo?>(
        context: context,
        delegate: _AppSearchDelegate(apps),
      );
      if (picked != null && mounted) {
        setState(() => _package.text = picked.package);
      }
    } on PlatformException {
      if (mounted) {
        setState(() => _validation = 'Installed apps unavailable. Try again.');
      }
    } on MissingPluginException {
      if (mounted) {
        setState(
          () => _validation = 'Installed apps unavailable on this platform.',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingApps = false);
    }
  }

  AppProfileData _profile() => AppProfileData(
    enabled: _enabled,
    gpu: _useGpu ? _gpu : null,
    gpuRange: _useGpuRange ? [_gpuMinHz, _gpuMaxHz] : null,
    gpuGovernor: _useGpuGovernor ? _gpuGovernor : null,
    cpu: {
      for (final entry in widget.initial.cpu.entries)
        if (!widget.controller.cpuPolicies.any(
          (policy) => '$policy' == entry.key,
        ))
          entry.key: entry.value,
      for (final policy in widget.controller.cpuPolicies)
        if (_useCpuGovernor[policy] == true || _useCpuRange[policy] == true)
          '$policy': CpuClusterData(
            governor: _useCpuGovernor[policy] == true
                ? _cpuGovernor[policy]
                : null,
            range: _useCpuRange[policy] == true
                ? [_cpuMinKHz[policy]!, _cpuMaxKHz[policy]!]
                : null,
          ),
    },
    cpuOnline: _useCpuOnline ? _cpuOnline : null,
    ufsScheduler: _useUfsScheduler ? _ufsScheduler : null,
    brightness: _useBrightness ? _brightness : null,
    swappiness: _useSwappiness ? _swappiness : null,
    charging: _useCharging ? _charging : null,
    bypass: _useBypass
        ? BypassData(enabled: _bypassEnabled, threshold: _bypassThreshold)
        : null,
    touch: _useTouch ? _touch : null,
    displayColor: _useDisplayColor ? _displayColor : null,
    displayTemp: _useDisplayTemp ? _displayTemp : null,
    sunlight: _useSunlight ? _sunlight : null,
    silky: _useSilky ? _silky : null,
    video: _useVideo ? _video : null,
    dolby: _useDolby ? _dolby : null,
    displayExpert: widget.initial.displayExpert,
    resolution: widget.initial.resolution,
    zram: widget.initial.zram,
    memoryDvfs: _useMemoryDvfs ? [_memoryMin, _memoryMax] : null,
    refresh: _useRefresh ? _refresh : null,
    fpsgo: _useFpsgo ? _fpsgo : null,
    chargeLimit: _useChargeLimit ? _chargeLimit : null,
  );

  List<int> _touchRates() => widget.controller.touchSupported
      ? frequencySteps(
          (widget.controller.touchDetail['rates'] as List?)
                  ?.whereType<num>()
                  .map((value) => value.toInt())
                  .toList() ??
              const <int>[],
        )
      : const [];

  List<int> _refreshRates() => frequencySteps(widget.controller.refreshRates);

  List<int> _displayModes(String key) {
    if (!widget.controller.displayStudioSupported) return const [];
    final labels = key == 'colorModes' ? _colorLabels : _tempLabels;
    return (widget.controller.displayStudio[key] as List?)
            ?.whereType<int>()
            .where(labels.containsKey)
            .toSet()
            .toList() ??
        const [];
  }

  bool get _chargingSupported =>
      widget.controller.chargingDetail['supported'] == true;

  bool get _fpsgoSupported => const [0, 1].contains(widget.controller.fpsgo);

  bool get _brightnessSupported {
    final value = widget.controller.settings['brightness'];
    return value is int && value >= 1 && value <= 255;
  }

  bool get _swappinessSupported {
    final value = widget.controller.settings['swappiness'];
    return value is int && value >= 0 && value <= 200;
  }

  // The daemon accepts Off or any integer percentage from 50 through 100.
  bool get _validChargeLimit =>
      _chargeLimit == 0 || (_chargeLimit >= 50 && _chargeLimit <= 100);

  List<int> _cpuOnlineChoices() {
    final states = widget.controller.cpu['coresOnline'];
    // GET cpu maps these seven booleans to Dash's cpu1..cpu7 hotplug nodes.
    // An incomplete bitmap cannot establish which cores are available.
    if (states is! List ||
        states.length != 7 ||
        states.any((state) => state is! bool)) {
      return const [];
    }
    return List.generate(states.length, (index) => index + 1);
  }

  bool _validCpuOnline() {
    final choices = _cpuOnlineChoices();
    return _cpuOnline.isNotEmpty &&
        _cpuOnline.toSet().length == _cpuOnline.length &&
        _cpuOnline.every(choices.contains) &&
        cpuPolicyGroups.every((group) => group.any(_cpuOnline.contains));
  }

  bool _validateChoices() {
    String? error;
    final memorySteps = frequencySteps(widget.controller.memoryDvfsSteps);
    if (_useBrightness &&
        (!_brightnessSupported || _brightness < 1 || _brightness > 255)) {
      error = 'Select a supported Brightness value or disable its override';
    } else if (_useSwappiness &&
        (!_swappinessSupported || _swappiness < 0 || _swappiness > 200)) {
      error = 'Select a supported Swappiness value or disable its override';
    } else if (_useFpsgo && !_fpsgoSupported) {
      error = 'Select a supported FPSGO switch or disable its override';
    } else if (_useDisplayColor &&
        !_displayModes('colorModes').contains(_displayColor)) {
      error = 'Select a supported Display colour or disable its override';
    } else if (_useDisplayTemp &&
        !_displayModes('temperatures').contains(_displayTemp)) {
      error = 'Select a supported White balance or disable its override';
    } else if (!widget.controller.displayStudioSupported &&
        (_useSunlight || _useSilky || _useVideo || _useDolby)) {
      final title = _useSunlight
          ? 'Sunlight readability'
          : _useSilky
          ? 'Silky rendering'
          : _useVideo
          ? 'Video enhancement'
          : 'Dolby Vision';
      error = 'Select a supported $title or disable its override';
    } else if (_useCharging &&
        (!_chargingSupported || !_chargeProfiles.contains(_charging))) {
      error = 'Select a supported Fast-charge limit or disable its override';
    } else if (_useChargeLimit &&
        (!widget.controller.chargeLimitSupported || !_validChargeLimit)) {
      error = 'Select a supported Charge limit or disable its override';
    } else if (_useBypass &&
        (!widget.controller.bypassSupported ||
            !_bypassThresholds.contains(_bypassThreshold))) {
      error =
          'Select a supported Bypass charging threshold or disable its override';
    } else if (_useCpuOnline && !_validCpuOnline()) {
      error =
          'Select available CPU cores and keep one core per policy online, or disable its override';
    } else if (_useTouch && !_touchRates().contains(_touch)) {
      error = 'Select a supported Touch report rate or disable its override';
    } else if (_useRefresh && !_refreshRates().contains(_refresh)) {
      error = 'Select a supported Refresh rate or disable its override';
    } else if (_useMemoryDvfs &&
        (!memorySteps.contains(_memoryMin) ||
            !memorySteps.contains(_memoryMax) ||
            _memoryMin > _memoryMax)) {
      error = 'Select a supported Memory DVFS range or disable its override';
    } else if (_useGpuRange &&
        (!_gpuSteps().contains(_gpuMinHz) ||
            !_gpuSteps().contains(_gpuMaxHz) ||
            _gpuMinHz > _gpuMaxHz)) {
      error = 'Select a supported GPU range or disable its override';
    } else if (_useGpuGovernor &&
        !widget.controller.gpuGovernors.contains(_gpuGovernor)) {
      error = 'Select a supported GPU governor or disable its override';
    } else if (_useUfsScheduler &&
        !widget.controller.ufsChoices.contains(_ufsScheduler)) {
      error = 'Select a supported UFS scheduler or disable its override';
    } else {
      for (final policy in widget.controller.cpuPolicies) {
        if (_useCpuRange[policy] == true &&
            (!_cpuSteps(policy).contains(_cpuMinKHz[policy]) ||
                !_cpuSteps(policy).contains(_cpuMaxKHz[policy]) ||
                _cpuMinKHz[policy]! > _cpuMaxKHz[policy]!)) {
          error =
              'Select a supported CPU policy$policy range or disable its override';
          break;
        }
        if (_useCpuGovernor[policy] == true &&
            !_cpuGovernors(policy).contains(_cpuGovernor[policy])) {
          error =
              'Select a supported CPU policy$policy governor or disable its override';
          break;
        }
      }
    }
    setState(() => _validation = error);
    return error == null;
  }

  Future<void> _save() async {
    final name = _package.text.trim();
    if (name.isEmpty || name.contains(RegExp(r'\s'))) {
      setState(() => _validation = 'Enter a package name with no spaces');
      return;
    }
    if (widget.initialPackage == null &&
        widget.controller.profiles.containsKey(name)) {
      setState(
        () => _validation =
            'A profile already exists for this app. Choose another app or edit its existing profile.',
      );
      return;
    }
    if (_useGpu && _useGpuRange) {
      setState(
        () => _validation = 'GPU profile and GPU range cannot both be set',
      );
      return;
    }
    if (!_validateChoices()) return;
    final ok = await widget.controller.saveProfile(name, _profile());
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _validation = widget.controller.error);
    }
  }

  Future<void> _saveAsPreset() async {
    if (!_validateChoices()) return;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _PresetNameDialog(),
    );
    if (name == null || !mounted) return;
    final ok = await widget.controller.savePreset(name, _profile());
    if (!mounted) return;
    if (!ok) {
      setState(() => _validation = widget.controller.error);
    }
  }

  Future<void> _previewFrequencyPreset(ProfileFrequencyPreset preset) async {
    final gpuRange = preset.range(_gpuSteps());
    final cpuRanges = <int, List<int>>{
      for (final policy in widget.controller.cpuPolicies)
        if (preset != ProfileFrequencyPreset.custom &&
            _cpuSteps(policy).isNotEmpty)
          policy: preset.range(_cpuSteps(policy))!,
    };
    final canUpdate = gpuRange != null || cpuRanges.isNotEmpty;
    String rangeLabel(List<int>? range, int multiplier) => range == null
        ? 'No range override'
        : '${_mhz(range.first * multiplier)}–${_mhz(range.last * multiplier)} MHz';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${preset.label} preview'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              preset == ProfileFrequencyPreset.custom
                  ? 'Custom keeps your current draft. Adjust the controls below to create your own configuration.'
                  : 'CPU/GPU minimums use the lowest published step. Maximums use the highest published step at or below ${preset.maximumPercent}% of each published maximum, or the lowest step when no lower step exists. These are starting points, not measured performance or battery guarantees.',
            ),
            const SizedBox(height: 12),
            const Text(
              'Only the draft changes. Save Profile persists it. Governors, Memory DVFS, and other settings stay unchanged.',
            ),
            if (preset != ProfileFrequencyPreset.custom) ...[
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('GPU'),
                subtitle: Text(
                  gpuRange == null
                      ? 'Skipped: frequency steps unavailable. Existing override retained.'
                      : '${_useGpu ? 'GPU profile $_gpu' : rangeLabel(_useGpuRange ? [_gpuMinHz, _gpuMaxHz] : null, 1)}\nNew: ${rangeLabel(gpuRange, 1)}${_useGpu ? '\nGPU profile override will be removed.' : ''}',
                ),
              ),
              for (final policy in widget.controller.cpuPolicies)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('CPU policy$policy'),
                  subtitle: Text(
                    cpuRanges[policy] == null
                        ? 'Skipped: frequency steps unavailable. Existing override retained.'
                        : '${rangeLabel(_useCpuRange[policy] == true ? [_cpuMinKHz[policy]!, _cpuMaxKHz[policy]!] : null, 1000)}\nNew: ${rangeLabel(cpuRanges[policy], 1000)}',
                  ),
                ),
              if (widget.controller.cpuPolicies.isEmpty)
                const Text('CPU skipped: no detected policies.'),
              if (!canUpdate)
                const Text('No supported frequency ranges to update.'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              preset == ProfileFrequencyPreset.custom ? 'Close' : 'Cancel',
            ),
          ),
          if (preset != ProfileFrequencyPreset.custom)
            FilledButton(
              onPressed: canUpdate ? () => Navigator.pop(context, true) : null,
              child: const Text('Use in draft'),
            ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      if (gpuRange != null) {
        _useGpu = false;
        _useGpuRange = true;
        _gpuMinHz = gpuRange.first;
        _gpuMaxHz = gpuRange.last;
      }
      for (final MapEntry(key: policy, value: range) in cpuRanges.entries) {
        _useCpuRange[policy] = true;
        _cpuMinKHz[policy] = range.first;
        _cpuMaxKHz[policy] = range.last;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final gpuGovernors = widget.controller.gpuGovernors;
    final ufsSchedulers = widget.controller.ufsChoices;
    final cpuOnlineChoices = _cpuOnlineChoices();

    final palette = DashPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.duplicateFrom != null
              ? 'Duplicate profile'
              : widget.initialPackage == null
              ? 'New per-app profile'
              : 'Edit ${widget.initialPackage}',
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.duplicateFrom case final source?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Copied from $source. Choose another app before saving.',
                      ),
                    ),
                  ExpansionTile(
                    title: const Text('General'),
                    initiallyExpanded: true,
                    maintainState: true,
                    children: [
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _package,
                        builder: (context, value, child) =>
                            value.text.trim().isEmpty
                            ? const SizedBox.shrink()
                            : AppIdentity(
                                package: value.text.trim(),
                                builder: (context, label, icon) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: icon,
                                  title: Text(label),
                                ),
                              ),
                      ),
                      TextField(
                        controller: _package,
                        enabled: widget.initialPackage == null,
                        decoration: InputDecoration(
                          labelText: 'Package',
                          hintText: 'com.example.game',
                          suffixIcon: widget.initialPackage == null
                              ? IconButton(
                                  tooltip: 'Clear selected app',
                                  onPressed: _package.clear,
                                  icon: const Icon(Icons.clear),
                                )
                              : null,
                        ),
                      ),
                      if (widget.initialPackage == null) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: _loadingApps ? null : _pickApp,
                            icon: const Icon(Icons.apps_outlined),
                            label: Text(
                              _loadingApps
                                  ? 'Loading apps…'
                                  : 'Choose installed app',
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Enable profile'),
                        subtitle: const Text(
                          'Activate automatically when this app opens',
                        ),
                        value: _enabled,
                        onChanged: (value) => setState(() => _enabled = value),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Frequency presets'),
                        subtitle: const Text(
                          'Preview a starting point, then customize the draft.',
                        ),
                        trailing: PopupMenuButton<ProfileFrequencyPreset>(
                          tooltip: 'Preview frequency preset',
                          icon: const Icon(Icons.tune),
                          onSelected: _previewFrequencyPreset,
                          itemBuilder: (context) => [
                            for (final preset in ProfileFrequencyPreset.values)
                              PopupMenuItem(
                                value: preset,
                                child: Text(preset.label),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  ExpansionTile(
                    title: const Text('GPU'),
                    initiallyExpanded: true,
                    maintainState: true,
                    children: [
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
                        onChanged: (value) =>
                            setState(() => _gpu = value.toInt()),
                      ),
                      FrequencyRangeField(
                        title: 'GPU range',
                        subtitle: '${_gpuSteps().length} kernel steps',
                        enabled: _useGpuRange,
                        stepsHz: _gpuSteps(),
                        minHz: _gpuMinHz,
                        maxHz: _gpuMaxHz,
                        onToggle: (value) => setState(() {
                          _useGpuRange = value;
                          if (value) {
                            _useGpu = false;
                            _gpuMinHz = _gpuSteps().first;
                            _gpuMaxHz = _gpuSteps().last;
                          }
                        }),
                        onChanged: (min, max) => setState(() {
                          _gpuMinHz = min;
                          _gpuMaxHz = max;
                        }),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('GPU governor'),
                        subtitle: gpuGovernors.isEmpty
                            ? const Text(
                                'Governor choices unavailable from kernel',
                              )
                            : _useGpuGovernor &&
                                  !gpuGovernors.contains(_gpuGovernor)
                            ? Text('Saved governor unavailable: $_gpuGovernor')
                            : null,
                        value: _useGpuGovernor,
                        onChanged: gpuGovernors.isEmpty && !_useGpuGovernor
                            ? null
                            : (value) => setState(() {
                                _useGpuGovernor = value;
                                if (value &&
                                    !gpuGovernors.contains(_gpuGovernor)) {
                                  _gpuGovernor = gpuGovernors.first;
                                }
                              }),
                      ),
                      if (_useGpuGovernor)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final value in gpuGovernors)
                              ChoiceChip(
                                label: Text(value),
                                selected: _gpuGovernor == value,
                                onSelected: (_) =>
                                    setState(() => _gpuGovernor = value),
                              ),
                          ],
                        ),
                    ],
                  ),
                  for (final policy in widget.controller.cpuPolicies)
                    ExpansionTile(
                      title: Text('CPU policy$policy settings'),
                      initiallyExpanded: true,
                      maintainState: true,
                      children: _cpuClusterControls(policy),
                    ),
                  ExpansionTile(
                    title: const Text('Advanced'),
                    initiallyExpanded: true,
                    maintainState: true,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('CPU cores online'),
                        subtitle: cpuOnlineChoices.isEmpty
                            ? const Text(
                                'CPU hotplug state unavailable from daemon',
                              )
                            : _useCpuOnline && !_validCpuOnline()
                            ? Text(
                                'CPU core selection needs correction: ${_cpuOnline.join(', ')}',
                              )
                            : const Text(
                                'Keep one core online per CPU policy. cpu0 stays online.',
                              ),
                        value: _useCpuOnline,
                        onChanged: cpuOnlineChoices.isEmpty && !_useCpuOnline
                            ? null
                            : (value) => setState(() => _useCpuOnline = value),
                      ),
                      if (_useCpuOnline)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final core in cpuOnlineChoices)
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
                        subtitle: ufsSchedulers.isEmpty
                            ? const Text(
                                'Scheduler choices unavailable from kernel',
                              )
                            : _useUfsScheduler &&
                                  !ufsSchedulers.contains(_ufsScheduler)
                            ? Text(
                                'Saved scheduler unavailable: $_ufsScheduler',
                              )
                            : null,
                        value: _useUfsScheduler,
                        onChanged: ufsSchedulers.isEmpty && !_useUfsScheduler
                            ? null
                            : (value) => setState(() {
                                _useUfsScheduler = value;
                                if (value &&
                                    !ufsSchedulers.contains(_ufsScheduler)) {
                                  _ufsScheduler = ufsSchedulers.first;
                                }
                              }),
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
                      Divider(color: palette.line),
                      _ToggleSlider(
                        key: const ValueKey('profile-brightness'),
                        title: 'Brightness',
                        subtitle: !_brightnessSupported
                            ? 'Brightness state unavailable from daemon'
                            : _useBrightness &&
                                  (_brightness < 1 || _brightness > 255)
                            ? 'Saved brightness outside 1–255. Disable its override.'
                            : null,
                        enabled: _useBrightness,
                        onToggle: !_brightnessSupported && !_useBrightness
                            ? null
                            : (value) => setState(() => _useBrightness = value),
                        value: _brightness.toDouble(),
                        min: 1,
                        max: 255,
                        label: '$_brightness / 255',
                        onChanged: _brightnessSupported
                            ? (value) =>
                                  setState(() => _brightness = value.toInt())
                            : null,
                      ),
                      _ToggleSlider(
                        key: const ValueKey('profile-swappiness'),
                        title: 'Swappiness',
                        subtitle: !_swappinessSupported
                            ? 'Swappiness state unavailable from daemon'
                            : _useSwappiness &&
                                  (_swappiness < 0 || _swappiness > 200)
                            ? 'Saved swappiness outside 0–200. Disable its override.'
                            : null,
                        enabled: _useSwappiness,
                        onToggle: !_swappinessSupported && !_useSwappiness
                            ? null
                            : (value) => setState(() => _useSwappiness = value),
                        value: _swappiness.toDouble(),
                        min: 0,
                        max: 200,
                        label: '$_swappiness',
                        onChanged: _swappinessSupported
                            ? (value) =>
                                  setState(() => _swappiness = value.toInt())
                            : null,
                      ),
                      Divider(color: palette.line),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Fast-charge limit'),
                        subtitle: !_chargingSupported
                            ? const Text(
                                'Fast-charge control unavailable from daemon',
                              )
                            : _useCharging &&
                                  !_chargeProfiles.contains(_charging)
                            ? Text(
                                'Saved fast-charge limit unavailable: $_charging%',
                              )
                            : null,
                        value: _useCharging,
                        onChanged: !_chargingSupported && !_useCharging
                            ? null
                            : (value) => setState(() => _useCharging = value),
                      ),
                      if (_useCharging && _chargingSupported)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final profile in _chargeProfiles)
                              ChoiceChip(
                                label: Text(
                                  profile == 0 ? 'Default' : '$profile%',
                                ),
                                selected: _charging == profile,
                                onSelected: (_) =>
                                    setState(() => _charging = profile),
                              ),
                          ],
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Charge limit'),
                        subtitle: !widget.controller.chargeLimitSupported
                            ? const Text(
                                'Charge limit control unavailable from daemon',
                              )
                            : _useChargeLimit && !_validChargeLimit
                            ? Text(
                                'Saved charge limit unavailable: $_chargeLimit%',
                              )
                            : null,
                        value: _useChargeLimit,
                        onChanged:
                            !widget.controller.chargeLimitSupported &&
                                !_useChargeLimit
                            ? null
                            : (value) =>
                                  setState(() => _useChargeLimit = value),
                      ),
                      if (_useChargeLimit &&
                          widget.controller.chargeLimitSupported)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final percent in ({
                              0,
                              60,
                              70,
                              80,
                              90,
                              100,
                              if (_validChargeLimit) _chargeLimit,
                            }.toList()..sort()))
                              ChoiceChip(
                                label: Text(percent == 0 ? 'Off' : '$percent%'),
                                selected: _chargeLimit == percent,
                                onSelected: (_) =>
                                    setState(() => _chargeLimit = percent),
                              ),
                          ],
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Bypass charging'),
                        subtitle: !widget.controller.bypassSupported
                            ? const Text(
                                'Bypass charging unavailable from daemon',
                              )
                            : _useBypass &&
                                  !_bypassThresholds.contains(_bypassThreshold)
                            ? Text(
                                'Saved bypass threshold unavailable: $_bypassThreshold%',
                              )
                            : null,
                        value: _useBypass,
                        onChanged:
                            !widget.controller.bypassSupported && !_useBypass
                            ? null
                            : (value) => setState(() => _useBypass = value),
                      ),
                      if (_useBypass && widget.controller.bypassSupported) ...[
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Pause above threshold'),
                          value: _bypassEnabled,
                          onChanged: (value) =>
                              setState(() => _bypassEnabled = value),
                        ),
                        if (_bypassEnabled)
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final threshold in _bypassThresholds)
                                ChoiceChip(
                                  label: Text(
                                    threshold == 0 ? 'Always' : '$threshold%',
                                  ),
                                  selected: _bypassThreshold == threshold,
                                  onSelected: (_) => setState(
                                    () => _bypassThreshold = threshold,
                                  ),
                                ),
                            ],
                          ),
                      ],
                      Divider(color: palette.line),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Touch report rate'),
                        subtitle: _touchRates().isEmpty
                            ? const Text('Touch rates unavailable from device')
                            : _useTouch && !_touchRates().contains(_touch)
                            ? Text('Saved rate unavailable: $_touch Hz')
                            : null,
                        value: _useTouch,
                        onChanged: _touchRates().isEmpty && !_useTouch
                            ? null
                            : (value) => setState(() {
                                _useTouch = value;
                                if (value && !_touchRates().contains(_touch)) {
                                  _touch = _touchRates().first;
                                }
                              }),
                      ),
                      if (_useTouch)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final hz in _touchRates())
                              ChoiceChip(
                                label: Text(touchRateLabel(hz)),
                                selected: _touch == hz,
                                onSelected: (_) => setState(() => _touch = hz),
                              ),
                          ],
                        ),
                      FrequencyRangeField(
                        title: 'Memory DVFS',
                        subtitle:
                            '${frequencySteps(widget.controller.memoryDvfsSteps).length} kernel steps',
                        enabled: _useMemoryDvfs,
                        stepsHz: widget.controller.memoryDvfsSteps,
                        minHz: _memoryMin,
                        maxHz: _memoryMax,
                        onToggle: (value) => setState(() {
                          _useMemoryDvfs = value;
                          if (value) {
                            final steps = frequencySteps(
                              widget.controller.memoryDvfsSteps,
                            );
                            _memoryMin = steps.first;
                            _memoryMax = steps.last;
                          }
                        }),
                        onChanged: (min, max) => setState(() {
                          _memoryMin = min;
                          _memoryMax = max;
                        }),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Refresh rate'),
                        subtitle: _refreshRates().isEmpty
                            ? const Text('Refresh rates unavailable from panel')
                            : _useRefresh && !_refreshRates().contains(_refresh)
                            ? Text('Saved rate unavailable: $_refresh Hz')
                            : null,
                        value: _useRefresh,
                        onChanged: _refreshRates().isEmpty && !_useRefresh
                            ? null
                            : (value) => setState(() {
                                _useRefresh = value;
                                if (value &&
                                    !_refreshRates().contains(_refresh)) {
                                  _refresh = _refreshRates().last;
                                }
                              }),
                      ),
                      if (_useRefresh)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final hz in _refreshRates())
                              ChoiceChip(
                                label: Text('$hz Hz'),
                                selected: _refresh == hz,
                                onSelected: (_) =>
                                    setState(() => _refresh = hz),
                              ),
                          ],
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('FPSGO'),
                        subtitle: Text(
                          _fpsgoSupported
                              ? 'Frame scheduling control, separate from FPS measurement'
                              : 'FPSGO switch unavailable from daemon',
                        ),
                        value: _useFpsgo,
                        onChanged: _fpsgoSupported || _useFpsgo
                            ? (value) => setState(() => _useFpsgo = value)
                            : null,
                      ),
                      if (_useFpsgo)
                        Wrap(
                          key: const ValueKey('profile-fpsgo'),
                          spacing: 8,
                          children: [
                            for (final (enabled, label) in [
                              (true, 'On'),
                              (false, 'Off'),
                            ])
                              ChoiceChip(
                                label: Text(label),
                                selected: _fpsgo == enabled,
                                onSelected: _fpsgoSupported
                                    ? (_) => setState(() => _fpsgo = enabled)
                                    : null,
                              ),
                          ],
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Display colour'),
                        subtitle: _displayModes('colorModes').isEmpty
                            ? const Text(
                                'Display colour modes unavailable from daemon',
                              )
                            : _useDisplayColor &&
                                  !_displayModes(
                                    'colorModes',
                                  ).contains(_displayColor)
                            ? Text('Saved mode unavailable: $_displayColor')
                            : null,
                        value: _useDisplayColor,
                        onChanged:
                            _displayModes('colorModes').isEmpty &&
                                !_useDisplayColor
                            ? null
                            : (value) =>
                                  setState(() => _useDisplayColor = value),
                      ),
                      if (_useDisplayColor)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final mode in _displayModes('colorModes'))
                              ChoiceChip(
                                label: Text(_colorLabels[mode]!),
                                selected: _displayColor == mode,
                                onSelected: (_) =>
                                    setState(() => _displayColor = mode),
                              ),
                          ],
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('White balance'),
                        subtitle: _displayModes('temperatures').isEmpty
                            ? const Text(
                                'White balance modes unavailable from daemon',
                              )
                            : _useDisplayTemp &&
                                  !_displayModes(
                                    'temperatures',
                                  ).contains(_displayTemp)
                            ? Text('Saved mode unavailable: $_displayTemp')
                            : null,
                        value: _useDisplayTemp,
                        onChanged:
                            _displayModes('temperatures').isEmpty &&
                                !_useDisplayTemp
                            ? null
                            : (value) =>
                                  setState(() => _useDisplayTemp = value),
                      ),
                      if (_useDisplayTemp)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final mode in _displayModes('temperatures'))
                              ChoiceChip(
                                label: Text(_tempLabels[mode]!),
                                selected: _displayTemp == mode,
                                onSelected: (_) =>
                                    setState(() => _displayTemp = mode),
                              ),
                          ],
                        ),
                      for (final (title, used, value, setUsed, setValue) in [
                        (
                          'Sunlight readability',
                          _useSunlight,
                          _sunlight,
                          (bool on) => _useSunlight = on,
                          (bool on) => _sunlight = on,
                        ),
                        (
                          'Silky rendering',
                          _useSilky,
                          _silky,
                          (bool on) => _useSilky = on,
                          (bool on) => _silky = on,
                        ),
                        (
                          'Video enhancement',
                          _useVideo,
                          _video,
                          (bool on) => _useVideo = on,
                          (bool on) => _video = on,
                        ),
                        (
                          'Dolby Vision',
                          _useDolby,
                          _dolby,
                          (bool on) => _useDolby = on,
                          (bool on) => _dolby = on,
                        ),
                      ])
                        Column(
                          key: ValueKey('profile-$title'),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(title),
                              subtitle: Text(
                                widget.controller.displayStudioSupported
                                    ? 'Set on enter, released on leave'
                                    : 'Display control unavailable from daemon',
                              ),
                              value: used,
                              onChanged:
                                  !widget.controller.displayStudioSupported &&
                                      !used
                                  ? null
                                  : (on) => setState(() => setUsed(on)),
                            ),
                            if (used &&
                                widget.controller.displayStudioSupported)
                              Wrap(
                                spacing: 8,
                                children: [
                                  for (final (enabled, label) in [
                                    (true, 'On'),
                                    (false, 'Off'),
                                  ])
                                    ChoiceChip(
                                      label: Text(label),
                                      selected: value == enabled,
                                      onSelected: (_) =>
                                          setState(() => setValue(enabled)),
                                    ),
                                ],
                              ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_validation != null) ...[
                ErrorBanner(message: _validation!),
                const SizedBox(height: 8),
              ],
              OverflowBar(
                spacing: 8,
                overflowSpacing: 8,
                alignment: MainAxisAlignment.end,
                children: [
                  if (!widget.controller.busy && widget.controller.connected)
                    TextButton(
                      onPressed: () => _saveAsPreset(),
                      child: const Text('Save as preset'),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: widget.controller.busy ? null : _save,
                    child: const Text('Save Profile'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Show the whole profiles/presets document for export.
Future<void> _openExport(
  BuildContext context,
  DashController controller,
) async {
  final document = const JsonEncoder.withIndent(
    '  ',
  ).convert({'profiles': controller.profiles, 'presets': controller.presets});
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: DashPalette.of(context).surface,
      title: const Text('Export profiles'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: SelectableText(
            document,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              color: DashPalette.of(context).text,
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Paste a JSON or base64 document and import it.
Future<void> _openImport(
  BuildContext context,
  DashController controller,
) async {
  final imported = await showDialog<bool>(
    context: context,
    builder: (context) => _ImportDialog(controller: controller),
  );
  if (imported == true && context.mounted) {
    await controller.refresh();
  }
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.controller});

  final DashController controller;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final raw = _text.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = 'Paste a JSON document first');
      return;
    }
    final ok = await widget.controller.importProfiles(raw);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _error = widget.controller.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: DashPalette.of(context).surface,
      title: const Text('Import profiles'),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _text,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'JSON or base64 document',
                hintText: '{"profiles":{...},"presets":{...}}',
                helperText: 'Matching profile and preset names are replaced.',
                helperMaxLines: 2,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              ErrorBanner(message: _error!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: widget.controller.busy ? null : _import,
          child: const Text('Import'),
        ),
      ],
    );
  }
}

class _PresetNameDialog extends StatefulWidget {
  const _PresetNameDialog();

  @override
  State<_PresetNameDialog> createState() => _PresetNameDialogState();
}

class _PresetNameDialogState extends State<_PresetNameDialog> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty || name.contains(RegExp(r'\s'))) {
      setState(
        () => _error = 'Preset name must be 1..=64 characters, no spaces',
      );
      return;
    }
    if (name.length > 64) {
      setState(() => _error = 'Preset name is too long');
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: DashPalette.of(context).surface,
      title: const Text('Preset name'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: 64,
            decoration: const InputDecoration(
              labelText: 'Name',
              hintText: 'gaming',
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            ErrorBanner(message: _error!),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

class _ToggleSlider extends StatelessWidget {
  const _ToggleSlider({
    super.key,
    required this.title,
    this.subtitle,
    required this.enabled,
    required this.onToggle,
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool enabled;
  final void Function(bool)? onToggle;
  final double value;
  final double min;
  final double max;
  final String label;
  final void Function(double)? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle!),
          value: enabled,
          onChanged: onToggle,
        ),
        if (enabled && onChanged != null && value >= min && value <= max)
          Slider(
            value: value,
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
    if (matches.isEmpty) {
      return Center(
        child: Text(
          apps.isEmpty ? 'No installed apps available' : 'No matching apps',
        ),
      );
    }
    return ListView.builder(
      itemCount: matches.length,
      itemBuilder: (context, index) {
        final app = matches[index];
        return AppIdentity(
          key: ValueKey(app.package),
          package: app.package,
          label: app.label,
          builder: (context, label, icon) => ListTile(
            leading: icon,
            title: Text(label),
            subtitle: Text(app.package),
            onTap: () => close(context, app),
          ),
        );
      },
    );
  }
}
