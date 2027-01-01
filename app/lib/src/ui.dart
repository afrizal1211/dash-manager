// Shared visual language for Dash Manager.
//
// Shared semantic colors, compact sections, accessible controls, and adaptive
// layouts for AMOLED, dark, light, and system appearance.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'controller.dart';

/// The app theme choice, persisted by the shell as one small preference.
enum DashThemeChoice { system, light, dark, amoled, dynamic }

const dashThemeOptions = <(DashThemeChoice, String, String)>[
  (DashThemeChoice.amoled, 'AMOLED Black', 'Pure black background'),
  (DashThemeChoice.dark, 'Dark', 'Graphite surfaces'),
  (DashThemeChoice.light, 'Light', 'Bright surfaces'),
  (DashThemeChoice.system, 'System', 'Follow the device setting'),
  (
    DashThemeChoice.dynamic,
    'Dynamic color',
    'System accent on supported devices',
  ),
];

/// Holds the active theme choice and notifies the app when it changes.
class DashThemeController extends ChangeNotifier {
  DashThemeController({
    DashThemeChoice initial = DashThemeChoice.amoled,
    this.onChanged,
  }) : _choice = initial;

  DashThemeChoice _choice;

  /// Called after a change, e.g. to persist the choice.
  final Future<void> Function(DashThemeChoice choice)? onChanged;

  DashThemeChoice get choice => _choice;

  bool compact = false;
  bool reduceMotion = false;
  bool _disposed = false;
  bool _compactEdited = false;
  bool _motionEdited = false;

  Future<void> setCompact(bool value) async {
    _compactEdited = true;
    compact = value;
    notifyListeners();
    await _saveOption('ui_compact', value);
  }

  Future<void> setReduceMotion(bool value) async {
    _motionEdited = true;
    reduceMotion = value;
    notifyListeners();
    await _saveOption('ui_reduce_motion', value);
  }

  Future<void> restoreOptions() async {
    for (final key in ['ui_compact', 'ui_reduce_motion']) {
      try {
        final value = await const MethodChannel(
          'dash_manager/prefs',
        ).invokeMethod<String>('get', {'key': key});
        if (_disposed) return;
        if (key == 'ui_compact' && !_compactEdited && value != null) {
          compact = value == 'true';
        }
        if (key == 'ui_reduce_motion' && !_motionEdited && value != null) {
          reduceMotion = value == 'true';
        }
      } on PlatformException {
        // Keep the session default when preferences are unavailable.
      } on MissingPluginException {
        // Desktop and tests may not provide Android preferences.
      }
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _saveOption(String key, bool value) async {
    try {
      await const MethodChannel(
        'dash_manager/prefs',
      ).invokeMethod<void>('set', {'key': key, 'value': value.toString()});
    } on PlatformException {
      // The preference still applies for this session.
    } on MissingPluginException {
      // The preference still applies for this session.
    }
  }

  Future<void> select(DashThemeChoice next) async {
    if (next == _choice) return;
    _choice = next;
    notifyListeners();
    await onChanged?.call(next);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Provides the [DashThemeController] to the settings screen.
class DashThemeScope extends InheritedNotifier<DashThemeController> {
  const DashThemeScope({
    super.key,
    required DashThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static DashThemeController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DashThemeScope>()?.notifier;

  /// The theme controller, which the settings screen always has.
  static DashThemeController of(BuildContext context) =>
      maybeOf(context) ?? DashThemeController();
}

/// Stores the theme choice in Android's SharedPreferences.
///
/// Missing plugin (desktop tests, old APK) means "no preference": the app
/// falls back to its default theme instead of failing.
class ThemePreference {
  const ThemePreference([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('dash_manager/prefs');

  static const _key = 'theme_mode';
  final MethodChannel _channel;

  Future<DashThemeChoice?> load() async {
    try {
      final saved = await _channel.invokeMethod<String>('get', {'key': _key});
      for (final choice in DashThemeChoice.values) {
        if (choice.name == saved) return choice;
      }
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
    return null;
  }

  Future<void> save(DashThemeChoice choice) async {
    try {
      await _channel.invokeMethod<void>('set', {
        'key': _key,
        'value': choice.name,
      });
    } on PlatformException {
      // The choice still applies for this session.
    } on MissingPluginException {
      // The choice still applies for this session.
    }
  }
}

/// Provides [DashController] to the screen tree.
class DashScope extends InheritedNotifier<DashController> {
  const DashScope({
    super.key,
    required DashController controller,
    required super.child,
  }) : super(notifier: controller);

  static DashController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<DashScope>();
    assert(scope != null, 'No DashScope above this widget');
    return scope!.notifier!;
  }
}

/// Rebuilds [builder] when the nearest [DashScope] changes.
class DashView extends StatelessWidget {
  const DashView({super.key, required this.builder});

  final Widget Function(BuildContext context, DashController controller)
  builder;

  @override
  Widget build(BuildContext context) {
    final controller = DashScope.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => builder(context, controller),
    );
  }
}

/// Formats a CPU frequency in kHz as MHz: 2400000 -> 2400.
String mhzLabel(int khz) {
  final mhz = khz / 1000;
  return mhz == mhz.roundToDouble()
      ? mhz.toStringAsFixed(0)
      : mhz.toStringAsFixed(1);
}

/// The accent set every card, chip and dot can pick from.
abstract final class DashAccents {
  static const azure = Color(0xFF59BCFF);
  static const cyan = Color(0xFF00E5FF);
  static const mint = Color(0xFF38E598);
  static const violet = Color(0xFFB087FF);
  static const amber = Color(0xFFFFA048);
  static const rose = Color(0xFFFF5376);
  static const titanium = Color(0xFFD0D7DE);

  static const all = <Color>[azure, cyan, mint, violet, amber, rose, titanium];
}

/// The app palette for one brightness.
///
/// Every screen reads it through [DashPalette.of] so both themes stay in one
/// place. AMOLED keeps a pure-black page with readable graphite surfaces.
@immutable
class DashPalette {
  const DashPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.line,
    required this.text,
    required this.muted,
    required this.accent,
    required this.warn,
    required this.danger,
    this.secondary = const Color(0xFF4CDEB6),
  });

  static const dark = DashPalette(
    brightness: Brightness.dark,
    background: Color(0xFF080A0D),
    surface: Color(0xFF11151B),
    surfaceHigh: Color(0xFF181F28),
    line: Color(0xFF262E38),
    text: Color(0xFFF3F6FA),
    muted: Color(0xFFA5B0BE),
    accent: Color(0xFF69B9F5),
    warn: Color(0xFFF5B85C),
    danger: Color(0xFFF16C7D),
    secondary: Color(0xFF8CA9C5),
  );

  static const light = DashPalette(
    brightness: Brightness.light,
    background: Color(0xFFF4F7FB),
    surface: Color(0xFFFCFDFF),
    surfaceHigh: Color(0xFFEEF3F8),
    line: Color(0xFFD2DCE7),
    text: Color(0xFF111925),
    muted: Color(0xFF566477),
    accent: Color(0xFF087AC7),
    warn: Color(0xFFB8730A),
    danger: Color(0xFFC6283F),
    secondary: Color(0xFF078F79),
  );

  static DashPalette of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DashPalette(
      brightness: theme.brightness,
      background: theme.scaffoldBackgroundColor,
      surface: scheme.surface,
      surfaceHigh: scheme.surfaceContainerHigh,
      line: scheme.outline,
      text: scheme.onSurface,
      muted: scheme.onSurfaceVariant,
      accent: scheme.primary,
      warn: scheme.tertiary,
      danger: scheme.error,
      secondary: scheme.secondary,
    );
  }

  Color get success => brightness == Brightness.dark
      ? const Color(0xFF4CCB91)
      : const Color(0xFF13784B);

  final Brightness brightness;

  /// Page behind every card.
  final Color background;

  /// Card and navigation bar fill.
  final Color surface;

  /// Raised fill: metric tiles, chips, disabled chips, inputs.
  final Color surfaceHigh;

  /// Hairline borders and dividers.
  final Color line;

  /// Primary text.
  final Color text;

  /// Secondary text and labels.
  final Color muted;

  /// Healthy / active / accent state.
  final Color accent;

  /// Owned control / warning state.
  final Color warn;

  /// Error state.
  final Color danger;

  /// Secondary accent used by hero gradients and healthy readouts.
  final Color secondary;
}

/// Light and dark Material 3 themes.
ThemeData dashTheme({
  Brightness brightness = Brightness.light,
  bool amoled = false,
  Color? primary,
  Color? secondary,
  bool compact = false,
}) {
  final base = brightness == Brightness.light
      ? DashPalette.light
      : DashPalette.dark;
  final palette = DashPalette(
    brightness: brightness,
    background: base.background,
    surface: base.surface,
    surfaceHigh: base.surfaceHigh,
    line: base.line,
    text: base.text,
    muted: base.muted,
    accent: primary ?? base.accent,
    secondary: secondary ?? base.secondary,
    warn: base.warn,
    danger: base.danger,
  );
  final scheme =
      ColorScheme.fromSeed(
        seedColor: palette.accent,
        brightness: brightness,
      ).copyWith(
        primary: primary ?? palette.accent,
        onPrimary: brightness == Brightness.dark
            ? const Color(0xFF082034)
            : Colors.white,
        secondary: secondary ?? palette.secondary,
        tertiary: palette.warn,
        error: palette.danger,
        surface: palette.surface,
        onSurface: palette.text,
        onSurfaceVariant: palette.muted,
        outline: palette.line,
        outlineVariant: palette.line,
        surfaceContainerLowest: palette.background,
        surfaceContainerLow: palette.surface,
        surfaceContainer: palette.surface,
        surfaceContainerHigh: palette.surfaceHigh,
        surfaceContainerHighest: palette.surfaceHigh,
      );
  return ThemeData(
    useMaterial3: true,
    visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: amoled ? Colors.black : palette.background,
    appBarTheme: AppBarTheme(
      backgroundColor: amoled ? Colors.black : palette.background,
      foregroundColor: palette.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: palette.text,
        fontSize: 25,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.5,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: palette.surfaceHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 72,
      indicatorColor: palette.accent.withValues(alpha: 0.24),
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? palette.accent
              : palette.muted,
        ),
      ),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? palette.accent
              : palette.muted,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.surfaceHigh,
      selectedColor: palette.accent.withValues(alpha: 0.2),
      disabledColor: palette.surfaceHigh,
      side: BorderSide(color: palette.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      labelStyle: TextStyle(color: palette.text, fontSize: 12),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: palette.accent,
      inactiveTrackColor: palette.line,
      thumbColor: palette.accent,
      overlayColor: palette.accent.withValues(alpha: 0.16),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.accent
            : palette.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? palette.accent.withValues(alpha: 0.35)
            : palette.surfaceHigh,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surfaceHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: palette.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: palette.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    dividerTheme: DividerThemeData(color: palette.line, thickness: 0.8),
    listTileTheme: ListTileThemeData(iconColor: palette.accent),
    textTheme: TextTheme(
      titleLarge: TextStyle(
        color: palette.text,
        fontSize: 22,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
      ),
      titleMedium: TextStyle(
        color: palette.text,
        fontSize: 16,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.15,
      ),
      bodyMedium: TextStyle(color: palette.text, fontSize: 14),
      bodySmall: TextStyle(color: palette.muted, fontSize: 12),
    ),
  );
}

/// The scrolling body every tab shares: one padding, one error banner.
class ScreenList extends StatelessWidget {
  const ScreenList({super.key, required this.builder});

  final List<Widget> Function(BuildContext context, DashController controller)
  builder;

  @override
  Widget build(BuildContext context) {
    return DashView(
      builder: (context, controller) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          if (controller.error != null) ...[
            ErrorBanner(message: controller.error!),
            const SizedBox(height: 12),
          ],
          ...builder(context, controller),
        ],
      ),
    );
  }
}

/// A section heading above a group of cards: small, uppercase, wide track.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: palette.muted.withValues(alpha: 0.78),
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.82,
              ),
            ),
          ),
          if (subtitle case final text?)
            Flexible(
              child: Text(text, style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      ),
    );
  }
}

/// A restrained icon chip shared across section headers.
class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    this.icon,
    this.child,
    required this.accent,
    this.size = 46,
  });

  final IconData? icon;
  final Widget? child;
  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(size * 0.30),
        border: Border.all(color: accent.withValues(alpha: 0.32), width: 0.85),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.045),
            blurRadius: 10,
            spreadRadius: -6,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      alignment: Alignment.center,
      child:
          child ??
          (icon != null
              ? Icon(icon, color: accent, size: size * 0.49)
              : const SizedBox.shrink()),
    );
  }
}

/// A compact page summary with an icon and optional actions.
class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.accent,
    this.trailing,
    this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color? accent;
  final Widget? trailing;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final active = accent ?? palette.accent;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: palette.surface,
        border: Border.all(color: active.withValues(alpha: 0.23)),
        boxShadow: [
          BoxShadow(
            color: active.withValues(alpha: 0.10),
            blurRadius: 24,
            spreadRadius: -7,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconTile(icon: icon, accent: active, size: 54),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 18.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        height: 1.25,
                        fontSize: 12.3,
                        color: palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          if (child != null) ...[const SizedBox(height: 14), child!],
        ],
      ),
    );
  }
}

/// A labelled card section.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.leading,
    required this.child,
    this.accent,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? leading;
  final Widget child;

  /// Icon chip and border tint; defaults to the palette accent.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    final dark = palette.brightness == Brightness.dark;
    final active = accent ?? palette.accent;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: dark
            ? const <BoxShadow>[]
            : const [
                BoxShadow(
                  color: Color(0x140C2943),
                  blurRadius: 18,
                  offset: Offset(0, 7),
                ),
              ],
      ),
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.line.withValues(alpha: 0.85)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (leading case final Widget icon) ...[
                      IconTile(accent: active, size: 40, child: icon),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (subtitle case final text?) ...[
                            const SizedBox(height: 3),
                            Text(
                              text,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                    ...[?trailing],
                  ],
                ),
                const SizedBox(height: 14),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A tappable card with a rounded icon tile.
class ItemCard extends StatelessWidget {
  const ItemCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    Widget body = Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 13, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.line.withValues(alpha: 0.85)),
      ),
      child: Row(
        children: [
          IconTile(icon: icon, accent: palette.accent, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 3),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 31,
            height: 31,
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.075),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              Icons.arrow_forward_ios_rounded,
              size: 13,
              color: palette.accent,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, child: body),
      ),
    );
  }
}

/// One numeric readout.
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.color,
    this.icon,
  });

  final String label;
  final String value;
  final String? unit;

  /// Value colour, defaulting to the palette text.
  final Color? color;

  /// Optional leading icon shown next to the label.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.line.withValues(alpha: 0.9)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: palette.muted),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            unit == null ? value : '$value $unit',
            style: TextStyle(
              color: color ?? palette.text,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// A compact status pill, e.g. Connected, OWNED, LIVE, ACTIVE.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Banner shown when the daemon refuses or cannot be reached.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.danger.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: palette.danger, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: TextStyle(color: palette.danger)),
          ),
        ],
      ),
    );
  }
}

/// A small ownership badge.
class OwnedBadge extends StatelessWidget {
  const OwnedBadge({super.key, required this.owned});

  final bool owned;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    return StatusPill(
      label: owned ? 'OWNED' : 'LIVE',
      color: owned ? palette.warn : palette.accent,
    );
  }
}

/// A non-scrolling metric grid that adapts to width and text scaling.
class MetricGrid extends StatelessWidget {
  const MetricGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 12.0;
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns =
          ((constraints.maxWidth + spacing) / (160 * scale + spacing))
              .floor()
              .clamp(1, 4);
      final width = (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final child in children)
            SizedBox(
              width: width,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 96),
                child: child,
              ),
            ),
        ],
      );
    },
  );
}
