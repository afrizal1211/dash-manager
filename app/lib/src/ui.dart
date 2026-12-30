/// Shared visual language for Dash Manager.
///
/// Dark, dense, hardware-first: readable numbers, clear ownership state, no
/// decoration competing with the controls.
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

/// The app's dark palette.
abstract final class DashColors {
  static const background = Color(0xFF0C0F14);
  static const surface = Color(0xFF161C24);
  static const surfaceHigh = Color(0xFF1E2631);
  static const line = Color(0xFF2A3543);
  static const text = Color(0xFFE8EDF5);
  static const muted = Color(0xFF96A4B8);
  static const accent = Color(0xFF4FD1C5);
  static const warn = Color(0xFFF6AD55);
  static const danger = Color(0xFFFC8181);
}

/// Dark Material 3 theme.
ThemeData dashTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: DashColors.accent,
    brightness: Brightness.dark,
    surface: DashColors.surface,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: DashColors.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: DashColors.background,
      foregroundColor: DashColors.text,
      surfaceTintColor: Colors.transparent,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: DashColors.surface,
      indicatorColor: DashColors.surfaceHigh,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          color: states.contains(WidgetState.selected)
              ? DashColors.accent
              : DashColors.muted,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: DashColors.surface,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: DashColors.line),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: DashColors.accent,
      inactiveTrackColor: DashColors.line,
      thumbColor: DashColors.accent,
      overlayColor: DashColors.accent.withValues(alpha: 0.16),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: DashColors.surfaceHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: DashColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: DashColors.line),
      ),
    ),
    textTheme: const TextTheme(
      titleLarge: TextStyle(color: DashColors.text, fontSize: 20),
      titleMedium: TextStyle(color: DashColors.text, fontSize: 16),
      bodyMedium: TextStyle(color: DashColors.text, fontSize: 14),
      bodySmall: TextStyle(color: DashColors.muted, fontSize: 12),
    ),
  );
}

/// A labelled card section.
class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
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
  });

  final String label;
  final String value;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DashColors.surfaceHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(
            unit == null ? value : '$value $unit',
            style: const TextStyle(
              color: DashColors.text,
              fontSize: 18,
              fontWeight: FontWeight.w600,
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
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DashColors.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DashColors.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: DashColors.danger, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: DashColors.danger),
            ),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: (owned ? DashColors.warn : DashColors.accent).withValues(
          alpha: 0.14,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        owned ? 'OWNED' : 'LIVE',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: owned ? DashColors.warn : DashColors.accent,
        ),
      ),
    );
  }
}
