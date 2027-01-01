import 'tuning_screen.dart';

enum ProfileFrequencyPreset {
  balanced('Balanced', 75),
  performance('Performance', 100),
  batteryFriendly('Battery Friendly', 50),
  custom('Custom', null);

  const ProfileFrequencyPreset(this.label, this.maximumPercent);

  final String label;
  final int? maximumPercent;

  /// Caps are rounded down to a published operating point, never interpolated.
  List<int>? range(List<int> publishedSteps) {
    final percent = maximumPercent;
    final steps = frequencySteps(publishedSteps);
    if (percent == null || steps.isEmpty) return null;
    final cap = steps.last * percent ~/ 100;
    return [
      steps.first,
      steps.where((step) => step <= cap).lastOrNull ?? steps.first,
    ];
  }
}
