// Shared visual language for Dash Manager.
//
// Hardware-first Material 3: live numbers first, clear ownership state, one
// card language across every screen, dark and light palettes.
library;

import 'package:flutter/material.dart';

import 'controller.dart';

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

  static const dark = DashPalette(
    brightness: Brightness.dark,
    background: Color(0xFF0C0F14),
    surface: Color(0xFF161C24),
    surfaceHigh: Color(0xFF1E2631),
    line: Color(0xFF2A3543),
    text: Color(0xFFE8EDF5),
    muted: Color(0xFF96A4B8),
    accent: Color(0xFF4FD1C5),
    warn: Color(0xFFF6AD55),
    danger: Color(0xFFFC8181),
  );

  static const light = DashPalette(
    brightness: Brightness.light,
    background: Color(0xFFF4F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFEAEFF5),
    line: Color(0xFFD5DCE6),
    text: Color(0xFF151C26),
    muted: Color(0xFF5B6778),
    accent: Color(0xFF0B8A80),
    warn: Color(0xFFB25E00),
    danger: Color(0xFFC62839),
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
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: palette.accent.withValues(alpha: 0.16),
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
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: palette.line),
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
                color: palette.text,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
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
                  IconTheme(
                    data: IconThemeData(color: palette.accent, size: 20),
                    child: icon,
                  ),
                  const SizedBox(width: 10),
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
