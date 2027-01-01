// Shared visual language for Dash Manager.
//
// Hardware-first Material 3: live numbers first, clear ownership state, one
// card language across every screen, dark and light palettes.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'controller.dart';

/// The app theme choice, persisted by the shell as one small preference.
enum DashThemeChoice { system, light, dark }

/// Holds the active theme choice and notifies the app when it changes.
class DashThemeController extends ChangeNotifier {
  DashThemeController({
    DashThemeChoice initial = DashThemeChoice.dark,
    this.onChanged,
  }) : _choice = initial;

  DashThemeChoice _choice;

  /// Called after a change, e.g. to persist the choice.
  final Future<void> Function(DashThemeChoice choice)? onChanged;

  DashThemeChoice get choice => _choice;

  Future<void> select(DashThemeChoice next) async {
    if (next == _choice) return;
    _choice = next;
    notifyListeners();
    await onChanged?.call(next);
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

/// The app palette for one brightness.
///
/// Every screen reads it through [DashPalette.of] so both themes stay in one
/// place. The dark palette is the original Dash Manager answer; the light one
/// keeps the same semantic roles on a light surface.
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
  });

  // Material 3 Expressive tones taken from the RvKernel Manager reference:
  // near-black page, raised violet-grey cards, pale lavender on-primary text,
  // blue primary container and warm coral tertiary.
  static const dark = DashPalette(
    brightness: Brightness.dark,
    background: Color(0xFF0E0E12),
    surface: Color(0xFF4D4162),
    surfaceHigh: Color(0xFF2D2839),
    line: Color(0xFF4A4458),
    text: Color(0xFFE0E3E8),
    muted: Color(0xFFC7C2D6),
    accent: Color(0xFF97CCF8),
    warn: Color(0xFFF0B8A0),
    danger: Color(0xFFFFB4AB),
  );

  static const light = DashPalette(
    brightness: Brightness.light,
    background: Color(0xFFF6F3FA),
    surface: Color(0xFFEAD9FF),
    surfaceHigh: Color(0xFFEDEDF2),
    line: Color(0xFFCAC4D0),
    text: Color(0xFF1C1B20),
    muted: Color(0xFF49454F),
    accent: Color(0xFF0B5C86),
    warn: Color(0xFF8A4A30),
    danger: Color(0xFFBA1A1A),
  );

  static DashPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light ? light : dark;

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
}

/// Dark and light Material 3 theme.
ThemeData dashTheme({Brightness brightness = Brightness.dark}) {
  final palette = brightness == Brightness.light
      ? DashPalette.light
      : DashPalette.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: palette.accent,
        brightness: brightness,
      ).copyWith(
        primary: palette.accent,
        onPrimary: Colors.white,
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
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      foregroundColor: palette.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: palette.text,
        fontSize: 20,
        fontWeight: FontWeight.w700,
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
      shape: RoundedRectangleBorder(
        // Material 3 Expressive extraLarge shape, like the RvKernel cards.
        borderRadius: BorderRadius.circular(28),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.surfaceHigh,
      selectedColor: palette.accent.withValues(alpha: 0.2),
      disabledColor: palette.surfaceHigh,
      side: BorderSide(color: palette.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: palette.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    listTileTheme: ListTileThemeData(iconColor: palette.accent),
    textTheme: TextTheme(
      titleLarge: TextStyle(
        color: palette.text,
        fontSize: 22,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        color: palette.text,
        fontSize: 16,
        fontWeight: FontWeight.w600,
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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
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

/// A section heading above a group of cards.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: palette.accent,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
          if (subtitle case final text?)
            Text(text, style: Theme.of(context).textTheme.bodySmall),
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
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? leading;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = DashPalette.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (leading case final Widget icon) ...[
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: palette.accent.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: IconTheme(
                      data: IconThemeData(color: palette.accent, size: 19),
                      child: icon,
                    ),
                  ),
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
                        const SizedBox(height: 2),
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
    );
  }
}

/// A tappable card with a round icon chip, the RvKernel ItemCard look.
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
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: palette.accent, size: 21),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          if (onTap != null) Icon(Icons.chevron_right, color: palette.muted),
        ],
      ),
    );
    if (onTap == null) return Card(child: body);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: body),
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.surfaceHigh,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.line.withValues(alpha: 0.6)),
      ),
      child: Column(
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            unit == null ? value : '$value $unit',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color ?? palette.text,
              fontSize: 18,
              fontWeight: FontWeight.w700,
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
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
        color: palette.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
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

/// A metric tile grid that keeps a 2-column layout and never scrolls itself.
class MetricGrid extends StatelessWidget {
  const MetricGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const spacing = 10.0;
    const ratio = 1.6;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - spacing) / 2;
        final height = width / ratio;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children)
              SizedBox(width: width, height: height, child: child),
          ],
        );
      },
    );
  }
}
