import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../daemon_client.dart';
import '../gaming.dart';
import '../ui.dart';
import 'app_identity.dart';

class GamingScreen extends StatefulWidget {
  const GamingScreen({super.key, required this.client, this.initialTab = 0});
  final DaemonClient client;
  final int initialTab;

  @override
  State<GamingScreen> createState() => _GamingScreenState();
}

class _GamingScreenState extends State<GamingScreen>
    with WidgetsBindingObserver {
  late final _repository = GamingRepository(widget.client);
  final _search = TextEditingController();
  Timer? _timer;
  Map<String, dynamic>? _data;
  Map<String, dynamic> _native = {};
  List<GameApp> _apps = [];
  String? _error;
  String? _appsError;
  bool _loading = false;
  bool _busy = false;
  String _filter = 'All';
  String _historySource = 'fpsgo_scheduler';

  Map<String, dynamic> get _config =>
      Map<String, dynamic>.from(_data?['config'] as Map? ?? const {});
  Map<String, dynamic> get _games =>
      Map<String, dynamic>.from(_config['games'] as Map? ?? const {});
  List<GameSession> get _sessions => (_data?['sessions'] as List? ?? const [])
      .map((row) => GameSession(Map<String, dynamic>.from(row as Map)))
      .toList();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh(apps: true);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        _refresh();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool apps = false}) async {
    if (_loading || _busy) return;
    _loading = true;
    try {
      final data = await _repository.load();
      final native = await _repository.status();
      if (!mounted) return;
      setState(() {
        _data = data;
        _native = native;
        _error = null;
      });
      if (apps) {
        try {
          final loaded = await _repository.apps();
          if (mounted) {
            setState(() {
              _apps = loaded;
              _appsError = null;
            });
          }
        } catch (error) {
          if (mounted) {
            setState(() => _appsError = 'Installed apps unavailable: $error');
          }
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      _loading = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _perform(Future<void> Function() operation) async {
    if (_busy || _loading) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        // Refresh without erasing an operation failure.
        final error = _error;
        await _refresh();
        if (mounted && error != null) setState(() => _error = error);
      }
    }
  }

  Future<void> _setting(String key, Object value) => _perform(() async {
    await _repository.configure({..._config, key: value});
  });

  Future<void> _gameSetting(GameApp app, String key, bool value) =>
      _perform(() async {
        final games = _games;
        games[app.package] = {
          'label': app.label,
          'overlay': false,
          'record': false,
          ...Map<String, dynamic>.from(games[app.package] as Map? ?? const {}),
          key: value,
        };
        final saved = games[app.package] as Map;
        if (saved['overlay'] != true && saved['record'] != true) {
          games.remove(app.package);
        }
        await _repository.configure({..._config, 'games': games});
      });

  Future<void> _clear([String? package]) async {
    if (!await _confirm(
      context,
      'Clear recorded history?',
      'Completed sessions ${package == null ? 'for all games' : 'for this game'} will be deleted. Active recording is preserved.',
    )) {
      return;
    }
    await _perform(() => _repository.clear(package));
  }

  @override
  Widget build(BuildContext context) {
    final active = _data?['active'] as Map?;
    final armed = _data?['armed'];
    final blocked = _busy || _loading || _data == null;
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Gaming'),
          actions: [
            IconButton(
              tooltip: 'Refresh games',
              onPressed: _busy || _loading ? null : () => _refresh(apps: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Games', icon: Icon(Icons.sports_esports_outlined)),
              Tab(text: 'History', icon: Icon(Icons.query_stats)),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: ErrorBanner(message: _error!),
                ),
              if (_data?['error'] case final String message)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: ErrorBanner(message: message),
                ),
              if (active != null || armed != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: SurfaceCard(
                    title: active == null
                        ? 'Ready for next launch'
                        : 'Recording · ${active['label'] ?? active['package']}',
                    subtitle: active == null
                        ? '$armed · launch within 30 seconds'
                        : '${gamingDuration((active['durationMs'] as num?)?.toInt() ?? 0)} · ${gamingSourceLabel(active['source'] as String?)}',
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonalIcon(
                        onPressed: blocked
                            ? null
                            : () => _perform(_repository.stop),
                        icon: const Icon(Icons.stop),
                        label: const Text('Stop recording'),
                      ),
                    ),
                  ),
                ),
              if (_loading && _data == null) const LinearProgressIndicator(),
              Expanded(
                child: TabBarView(
                  children: [_gamesPage(blocked), _historyPage(blocked)],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _gamesPage(bool blocked) {
    final games = _games;
    final apps = <String, GameApp>{for (final app in _apps) app.package: app};
    for (final entry in games.entries) {
      final config = entry.value as Map;
      apps.putIfAbsent(
        entry.key,
        () => GameApp(
          package: entry.key,
          label: config['label'] as String? ?? entry.key,
        ),
      );
    }
    final query = _search.text.toLowerCase().trim();
    bool records(GameApp app) =>
        (games[app.package] as Map?)?['record'] == true ||
        (_config['autoRecordAll'] == true &&
            (app.game || games.containsKey(app.package)));
    final visible =
        apps.values.where((app) {
          final selected = games[app.package] as Map?;
          final filter = switch (_filter) {
            'User Apps' => !app.system,
            'Targets' => selected?['overlay'] == true,
            'Recording' => records(app),
            _ => true,
          };
          return filter &&
              (app.label.toLowerCase().contains(query) ||
                  app.package.toLowerCase().contains(query));
        }).toList()..sort((a, b) {
          final targetA = a.game || games.containsKey(a.package);
          final targetB = b.game || games.containsKey(b.package);
          return targetA != targetB
              ? (targetA ? -1 : 1)
              : a.label.toLowerCase().compareTo(b.label.toLowerCase());
        });
    return ListView(
      key: const ValueKey('gaming-app-list'),
      padding: const EdgeInsets.all(16),
      children: [
        SurfaceCard(
          title: 'Automatic gaming tools',
          subtitle:
              'Settings persist independently of Per-App tuning profiles.',
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                key: ValueKey('gaming-source-${_config['fpsSource']}'),
                initialValue:
                    _config['fpsSource'] as String? ?? 'fpsgo_scheduler',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Overlay & recording source',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'fpsgo_scheduler',
                    child: Text('Scheduler (FPSGO)'),
                  ),
                  DropdownMenuItem(
                    value: 'surfaceflinger_presentation',
                    child: Text('Presentation (root)'),
                  ),
                ],
                onChanged:
                    blocked ||
                        _data?['active'] != null ||
                        _data?['armed'] != null
                    ? null
                    : (value) {
                        if (value != null) _setting('fpsSource', value);
                      },
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Applies to all overlay styles and new sessions. Stop recording before changing source. Missing readings stay unavailable; no automatic fallback.',
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-start on target apps'),
                subtitle: const Text(
                  'Start overlay for selected targets; stop when the app exits. Manual overlays are preserved.',
                ),
                value: _config['autoOverlay'] == true,
                onChanged: blocked || _native['overlayAllowed'] != true
                    ? null
                    : (v) => _setting('autoOverlay', v),
              ),
              const Divider(),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-record all games'),
                subtitle: const Text(
                  'Record Android-recognized games and apps with saved game settings. Otherwise use each app’s Record choice.',
                ),
                value: _config['autoRecordAll'] == true,
                onChanged: blocked ? null : (v) => _setting('autoRecordAll', v),
              ),
              const Text(
                'Every 2 seconds · up to 30 sessions · 2-hour segments. No tuning controls are changed.',
              ),
            ],
          ),
        ),
        if (_native['connected'] != true ||
            _native['overlayAllowed'] != true) ...[
          const SizedBox(height: 12),
          SurfaceCard(
            title: 'Access required',
            subtitle:
                'Accessibility supplies the focused game. Overlay permission is needed only for automatic overlays.',
            child: Wrap(
              spacing: 8,
              children: [
                if (_native['connected'] != true)
                  TextButton.icon(
                    onPressed: () => _perform(
                      () => const MethodChannel(
                        'dash_manager/apps',
                      ).invokeMethod<void>('accessibilitySettings'),
                    ),
                    icon: const Icon(Icons.accessibility_new),
                    label: const Text('Accessibility settings'),
                  ),
                if (_native['overlayAllowed'] != true)
                  TextButton.icon(
                    onPressed: () => _perform(
                      () => const MethodChannel(
                        'dash_manager/overlay',
                      ).invokeMethod<void>('permission'),
                    ),
                    icon: const Icon(Icons.layers_outlined),
                    label: const Text('Overlay permission'),
                  ),
              ],
            ),
          ),
        ],
        if (_native['overlayError'] case final String message) ...[
          const SizedBox(height: 12),
          ErrorBanner(message: message),
        ],
        if (_appsError != null) ...[
          const SizedBox(height: 12),
          ErrorBanner(message: _appsError!),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _search,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search apps or games',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final filter in ['All', 'User Apps', 'Targets', 'Recording'])
              ChoiceChip(
                label: Text(filter),
                selected: _filter == filter,
                onSelected: (_) => setState(() => _filter = filter),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '${visible.length} apps · overlay and recording are separate choices',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          const SurfaceCard(
            title: 'No matching games',
            subtitle:
                'Refresh the installed-app list or change your search and filter.',
            child: SizedBox.shrink(),
          ),
        for (final app in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppIdentity(
              package: app.package,
              label: app.label,
              builder: (context, label, icon) {
                final settings = games[app.package] as Map?;
                final all =
                    _config['autoRecordAll'] == true &&
                    (app.game || settings != null);
                return SurfaceCard(
                  title: label,
                  subtitle: app.package,
                  leading: icon,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilterChip(
                            label: const Text('Auto overlay'),
                            selected: settings?['overlay'] == true,
                            onSelected: blocked
                                ? null
                                : (v) => _gameSetting(app, 'overlay', v),
                          ),
                          FilterChip(
                            label: Text(all ? 'Record · all games' : 'Record'),
                            selected: records(app),
                            onSelected: blocked || all
                                ? null
                                : (v) => _gameSetting(app, 'record', v),
                          ),
                          if (app.game) const Text('Android game'),
                          if (app.system) const Text('System'),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            onPressed: blocked
                                ? null
                                : () => _perform(
                                    () => _repository.launch(app.package),
                                  ),
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('Launch'),
                          ),
                          TextButton.icon(
                            onPressed: blocked || _native['connected'] != true
                                ? null
                                : () => _perform(
                                    () => _repository.launch(
                                      app.package,
                                      record: true,
                                    ),
                                  ),
                            icon: const Icon(
                              Icons.fiber_manual_record,
                              size: 16,
                            ),
                            label: const Text('Launch & record'),
                          ),
                          if (settings != null)
                            TextButton(
                              onPressed: blocked
                                  ? null
                                  : () => _perform(() async {
                                      final saved = _games..remove(app.package);
                                      await _repository.configure({
                                        ..._config,
                                        'games': saved,
                                      });
                                    }),
                              child: const Text('Remove settings'),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _historyPage(bool blocked) {
    final allSessions = _sessions;
    final sources = {
      'fpsgo_scheduler',
      'surfaceflinger_presentation',
      ...allSessions.map((s) => s.source),
    };
    final sessions = allSessions
        .where((s) => s.source == _historySource)
        .toList();
    final groups = <String, List<GameSession>>{};
    for (final session in sessions) {
      groups.putIfAbsent(session.package, () => []).add(session);
    }
    final count = sessions.fold<int>(0, (n, s) => n + s.fpsCount);
    final mean = count == 0
        ? null
        : sessions.fold<double>(0, (n, s) => n + (s.avgFps ?? 0) * s.fpsCount) /
              count;
    final peaks = sessions.map((s) => s.maxFps).nonNulls.toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: DropdownButtonFormField<String>(
            initialValue: _historySource,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'History measurement source',
            ),
            items: [
              for (final source in sources)
                DropdownMenuItem(
                  value: source,
                  child: Text(gamingSourceLabel(source)),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _historySource = value);
            },
          ),
        ),
        Expanded(
          child: _HistoryList(
            key: ValueKey(_historySource),
            groups: groups,
            totalSessions: sessions.length,
            avgFps: mean,
            peakFps: peaks.isEmpty ? null : peaks.reduce(math.max),
            onClear: blocked || sessions.isEmpty ? null : () => _clear(),
            onOpen: (rows) async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => GameAnalyticsScreen(
                    repository: _repository,
                    sessions: rows,
                  ),
                ),
              );
              if (mounted) _refresh();
            },
            onClearGame: blocked ? null : (package) => _clear(package),
          ),
        ),
      ],
    );
  }
}

class _HistoryList extends StatefulWidget {
  const _HistoryList({
    super.key,
    required this.groups,
    required this.totalSessions,
    required this.avgFps,
    required this.peakFps,
    required this.onOpen,
    this.onClear,
    this.onClearGame,
  });
  final Map<String, List<GameSession>> groups;
  final int totalSessions;
  final double? avgFps;
  final double? peakFps;
  final VoidCallback? onClear;
  final void Function(String)? onClearGame;
  final void Function(List<GameSession>) onOpen;
  @override
  State<_HistoryList> createState() => _HistoryListState();
}

class _HistoryListState extends State<_HistoryList> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final entries = widget.groups.entries.where(
      (entry) =>
          entry.key.toLowerCase().contains(_query) ||
          entry.value.first.label.toLowerCase().contains(_query),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SurfaceCard(
          title: 'Performance overview',
          subtitle: 'Completed sessions · one measurement source per view',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MetricGrid(
                children: [
                  MetricTile(label: 'Games', value: '${widget.groups.length}'),
                  MetricTile(
                    label: 'Sessions',
                    value: '${widget.totalSessions}',
                  ),
                  MetricTile(
                    label: 'Average sampled FPS',
                    value: gamingValue(widget.avgFps),
                  ),
                  MetricTile(
                    label: 'Peak sampled FPS',
                    value: gamingValue(widget.peakFps),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: widget.onClear,
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Clear all history'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search recorded games',
          ),
          onChanged: (value) =>
              setState(() => _query = value.toLowerCase().trim()),
        ),
        const SizedBox(height: 16),
        if (entries.isEmpty)
          const SurfaceCard(
            title: 'No recorded sessions',
            subtitle:
                'Choose Record for a game or enable automatic recording in Games. Missing FPS remains unavailable.',
            child: SizedBox.shrink(),
          ),
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppIdentity(
              package: entry.key,
              label: entry.value.first.label,
              builder: (context, label, icon) => SurfaceCard(
                title: label,
                subtitle:
                    'Last played ${gamingDate(entry.value.first.startedMs)}',
                leading: icon,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${entry.value.length} sessions · ${gamingDuration(entry.value.fold(0, (sum, s) => sum + s.durationMs))} recorded',
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => widget.onOpen(entry.value),
                          icon: const Icon(Icons.query_stats),
                          label: const Text('View analytics'),
                        ),
                        IconButton(
                          tooltip: 'Clear game history',
                          onPressed: widget.onClearGame == null
                              ? null
                              : () => widget.onClearGame!(entry.key),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class GameAnalyticsScreen extends StatefulWidget {
  const GameAnalyticsScreen({
    super.key,
    required this.repository,
    required this.sessions,
  });
  final GamingRepository repository;
  final List<GameSession> sessions;
  @override
  State<GameAnalyticsScreen> createState() => _GameAnalyticsScreenState();
}

class _GameAnalyticsScreenState extends State<GameAnalyticsScreen> {
  late final List<GameSession> _summaries = List.of(widget.sessions);
  final Map<String, GameSession> _cache = {};
  final Set<String> _comparison = {};
  late String _selected = widget.sessions.first.id;
  List<GameSession> _loaded = [];
  bool _busy = false;
  String? _error;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<GameSession> _fetch(GameSession row) async =>
      _cache[row.id] ??= await widget.repository.session(row.id);

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
      _loaded = [];
    });
    try {
      final rows = <GameSession>[];
      for (final row in _summaries.where(
        (s) => _selected == 'all' || s.id == _selected,
      )) {
        rows.add(await _fetch(row));
      }
      if (rows.map((s) => s.source).toSet().length > 1) {
        throw StateError(
          'Select sessions from one measurement source for analytics.',
        );
      }
      if (mounted && generation == _generation) setState(() => _loaded = rows);
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _error = '$error');
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _export(List<GameSession> rows) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final complete = <GameSession>[];
      for (final row in rows) {
        complete.add(await _fetch(row));
      }
      if (!mounted) return;
      final saved = await widget.repository.export(complete);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(saved ? 'Session JSON exported' : 'Export cancelled'),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(GameSession row) async {
    if (!await _confirm(
      context,
      'Delete session?',
      '${gamingDate(row.startedMs)} · ${gamingDuration(row.durationMs)} will be removed.',
    )) {
      return;
    }
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.delete(row.id);
      if (!mounted) return;
      if (_summaries.length == 1) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        _summaries.removeWhere((s) => s.id == row.id);
        _cache.remove(row.id);
        _comparison.remove(row.id);
        if (_selected == row.id) _selected = _summaries.first.id;
      });
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final samples = <Map<String, dynamic>>[];
    var offset = 0;
    for (final session in _loaded) {
      for (final sample in session.samples) {
        samples.add({
          ...sample,
          'tMs': (gamingNumber(sample['tMs']) ?? 0) + offset,
          '_session': session.id,
        });
      }
      offset += session.durationMs;
    }
    final stats = GamingStatistics(samples);
    final duration = _loaded.fold<int>(0, (sum, s) => sum + s.durationMs);
    return Scaffold(
      appBar: AppBar(
        title: Text(_summaries.first.label),
        actions: [
          IconButton(
            tooltip: 'Export selected sessions',
            onPressed: _busy || _loaded.isEmpty ? null : () => _export(_loaded),
            icon: const Icon(Icons.file_download_outlined),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null) ...[
              ErrorBanner(message: _error!),
              const SizedBox(height: 12),
            ],
            DropdownButtonFormField<String>(
              initialValue: _selected,
              key: ValueKey(_selected),
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Analytics selection',
              ),
              items: [
                const DropdownMenuItem(
                  value: 'all',
                  child: Text('All sessions'),
                ),
                for (final row in _summaries)
                  DropdownMenuItem(
                    value: row.id,
                    child: Text(
                      gamingDate(row.startedMs),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _selected = value);
                        _load();
                      }
                    },
            ),
            const SizedBox(height: 16),
            if (_busy) const LinearProgressIndicator(),
            SurfaceCard(
              title: '${_loaded.length} sessions · ${gamingDuration(duration)}',
              subtitle:
                  '${gamingSourceLabel(_loaded.isEmpty ? _summaries.first.source : _loaded.first.source)} · matched game threads or SurfaceView only. Samples every 2 seconds; missing data is excluded from statistics.',
              child: MetricGrid(
                children: [
                  _metric('Average FPS', stats.average('fps')),
                  _metric('Minimum FPS', stats.minFps),
                  _metric('Maximum FPS', stats.maximum('fps')),
                  _metric('FPS variance', stats.variance, ' FPS²'),
                  _metric('5th percentile sampled FPS', stats.fifthPercentile),
                  _metric('Samples ≥45 FPS', stats.above45, '%'),
                  _metric('FPS coverage', stats.coverage, '%'),
                  _metric(
                    'Valid FPS samples',
                    stats.values('fps').length.toDouble(),
                  ),
                  _metric(
                    'Max battery temperature',
                    stats.maximum('batteryTempC'),
                    ' °C',
                  ),
                  _metric(
                    'Max CPU temperature',
                    stats.maximum('cpuTempC'),
                    ' °C',
                  ),
                  _metric(
                    'Max GPU temperature',
                    stats.maximum('gpuTempC'),
                    ' °C',
                  ),
                  _metric(
                    'Average battery power',
                    stats.average('batteryPowerW'),
                    ' W',
                  ),
                  _metric('Average CPU load', stats.average('cpuPercent'), '%'),
                  _metric('Average GPU load', stats.average('gpuPercent'), '%'),
                  _metric(
                    'Average RAM usage',
                    stats.average('ramPercent'),
                    '%',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: 'Sampled FPS & temperature',
              subtitle:
                  'Left axis: FPS · Right axis: °C. Missing readings leave gaps.',
              child: _GamingPlot(samples: samples),
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              title: _summaries.first.source == 'surfaceflinger_presentation'
                  ? 'Mean presentation interval'
                  : 'Estimated frame interval',
              subtitle: _summaries.first.source == 'surfaceflinger_presentation'
                  ? 'Mean interval between actual presentations in each sampled window. This is not rendering time or a per-frame trace.'
                  : '1000 ÷ sampled FPS (ms). This is not a measured frame-time trace; zero FPS leaves a gap.',
              child: _GamingPlot(
                samples: samples,
                intervals: true,
                presented:
                    _summaries.first.source == 'surfaceflinger_presentation',
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Battery power keeps the driver sign. Temperature statistics use their own sensors. The 5th percentile and ≥45 FPS figures describe samples, not individual frames.',
            ),
            const SizedBox(height: 16),
            Text(
              'Recorded sessions (${_summaries.length})',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Select two sessions to compare their sampled statistics.',
            ),
            const SizedBox(height: 8),
            for (final row in _summaries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SurfaceCard(
                  title: gamingDate(row.startedMs),
                  subtitle:
                      '${gamingDuration(row.durationMs)} · ${gamingSourceLabel(row.source)} · ${row.reason.replaceAll('_', ' ')}',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Average ${gamingValue(row.avgFps)} FPS · Min ${gamingValue(row.minFps)} · Peak ${gamingValue(row.maxFps)} · ${row.fpsCount}/${row.sampleCount} FPS samples',
                      ),
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilterChip(
                            label: const Text('Compare'),
                            selected: _comparison.contains(row.id),
                            onSelected:
                                _busy ||
                                    (_comparison.length == 2 &&
                                        !_comparison.contains(row.id))
                                ? null
                                : (value) {
                                    setState(() {
                                      if (!value) {
                                        _comparison.remove(row.id);
                                      } else if (_comparison.length < 2) {
                                        _comparison.add(row.id);
                                      }
                                    });
                                  },
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () {
                                    setState(() => _selected = row.id);
                                    _load();
                                  },
                            child: const Text('Details'),
                          ),
                          IconButton(
                            tooltip: 'Export session',
                            onPressed: _busy ? null : () => _export([row]),
                            icon: const Icon(Icons.file_download_outlined),
                          ),
                          IconButton(
                            tooltip: 'Delete session',
                            onPressed: _busy ? null : () => _delete(row),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            if (_comparison.length == 2) _comparisonTable(),
          ],
        ),
      ),
    );
  }

  Widget _comparisonTable() {
    final rows = _summaries.where((s) => _comparison.contains(s.id)).toList();
    return SurfaceCard(
      title: 'Session comparison',
      subtitle: rows
          .map((s) => gamingSourceLabel(s.source))
          .toSet()
          .join(' / '),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: [
            const DataColumn(label: Text('Metric')),
            for (final row in rows)
              DataColumn(label: Text(gamingDate(row.startedMs))),
          ],
          rows: [
            DataRow(
              cells: [
                const DataCell(Text('Duration')),
                for (final row in rows)
                  DataCell(Text(gamingDuration(row.durationMs))),
              ],
            ),
            DataRow(
              cells: [
                const DataCell(Text('Average FPS')),
                for (final row in rows) DataCell(Text(gamingValue(row.avgFps))),
              ],
            ),
            DataRow(
              cells: [
                const DataCell(Text('Minimum FPS')),
                for (final row in rows) DataCell(Text(gamingValue(row.minFps))),
              ],
            ),
            DataRow(
              cells: [
                const DataCell(Text('Maximum FPS')),
                for (final row in rows) DataCell(Text(gamingValue(row.maxFps))),
              ],
            ),
            DataRow(
              cells: [
                const DataCell(Text('FPS coverage')),
                for (final row in rows)
                  DataCell(
                    Text(
                      row.sampleCount == 0
                          ? '--'
                          : gamingValue(
                              100 * row.fpsCount / row.sampleCount,
                              '%',
                            ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(String label, double? value, [String unit = '']) =>
      MetricTile(label: label, value: gamingValue(value, unit));
}

Future<bool> _confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    ) ??
    false;

class _GamingPlot extends StatelessWidget {
  const _GamingPlot({
    required this.samples,
    this.intervals = false,
    this.presented = false,
  });
  final List<Map<String, dynamic>> samples;
  final bool intervals;
  final bool presented;
  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final lines = intervals
        ? {presented ? 'meanPresentIntervalMs' : 'fps': palette.accent}
        : {
            'fps': palette.accent,
            'batteryTempC': Colors.green,
            'cpuTempC': Colors.orange,
            'gpuTempC': Colors.purple,
          };
    final hasReadings = samples.any(
      (s) => lines.keys.any((key) {
        final value = gamingNumber(s[key]);
        return value != null && (!intervals || value > 0);
      }),
    );
    if (!hasReadings) {
      return const SizedBox(
        height: 150,
        child: Center(child: Text('No available samples for this chart')),
      );
    }
    return Column(
      children: [
        SizedBox(
          height: 220,
          child: CustomPaint(
            size: const Size(double.infinity, 220),
            painter: _GamingPainter(samples, lines, palette.muted, intervals),
          ),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final entry in lines.entries)
              Text(switch (entry.key) {
                'fps' => intervals ? 'Estimated interval · ms' : 'FPS',
                'meanPresentIntervalMs' => 'Mean presentation interval · ms',
                'cpuTempC' => 'CPU °C',
                'gpuTempC' => 'GPU °C',
                _ => 'Battery °C',
              }, style: TextStyle(color: entry.value, fontSize: 12)),
          ],
        ),
      ],
    );
  }
}

class _GamingPainter extends CustomPainter {
  _GamingPainter(this.samples, this.lines, this.labelColor, this.intervals);
  final List<Map<String, dynamic>> samples;
  final Map<String, Color> lines;
  final Color labelColor;
  final bool intervals;
  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      34,
      12,
      math.max(35, size.width - 32),
      size.height - 28,
    );
    final times = samples.map((s) => gamingNumber(s['tMs'])).nonNulls;
    final duration = times.isEmpty
        ? 1.0
        : math.max(1.0, times.reduce(math.max));
    double? value(Map<String, dynamic> row, String key) {
      final n = gamingNumber(row[key]);
      return intervals && key == 'fps'
          ? (n == null || n <= 0 ? null : 1000 / n)
          : n;
    }

    final fps = samples.map((s) => value(s, lines.keys.first)).nonNulls;
    final maximum = fps.isEmpty
        ? 60.0
        : math.max(
            intervals ? 20.0 : 60.0,
            (fps.reduce(math.max) / 10).ceil() * 10.0,
          );
    void text(String value, Offset point) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(color: labelColor, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, point);
    }

    final grid = Paint()
      ..color = labelColor.withValues(alpha: .16)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = plot.bottom - i * plot.height / 4;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      text('${(maximum * i / 4).round()}', Offset(0, y - 6));
      if (!intervals) text('${25 * i}°', Offset(plot.right + 3, y - 6));
    }
    for (var i = 0; i <= 2; i++) {
      text(
        gamingDuration((duration * i / 2).round()),
        Offset(
          plot.left + i * plot.width / 2 - (i == 2 ? 28 : 0),
          plot.bottom + 8,
        ),
      );
    }
    // Bound drawing cost without inventing continuity across missing buckets.
    final stride = math.max(1, (samples.length / 600).ceil());
    for (final entry in lines.entries) {
      final path = Path();
      var penDown = false;
      Object? previousSession;
      for (var i = 0; i < samples.length; i += stride) {
        final row = samples[i];
        final bucket = samples.skip(i).take(stride);
        final n = bucket.any((s) => value(s, entry.key) == null)
            ? null
            : value(row, entry.key);
        final time = gamingNumber(row['tMs']);
        if (n == null || time == null) {
          penDown = false;
          continue;
        }
        if (previousSession != row['_session']) penDown = false;
        previousSession = row['_session'];
        final limit = entry.key == 'fps' ? maximum : 100.0;
        final point = Offset(
          plot.left + (time / duration).clamp(0, 1) * plot.width,
          plot.bottom - (n / limit).clamp(0, 1) * plot.height,
        );
        if (penDown) {
          path.lineTo(point.dx, point.dy);
        } else {
          path.moveTo(point.dx, point.dy);
          canvas.drawCircle(point, 1.6, Paint()..color = entry.value);
        }
        penDown = true;
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = entry.value
          ..strokeWidth = intervals ? 2.5 : 1.7
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GamingPainter oldDelegate) => true;
}
