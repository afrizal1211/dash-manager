import 'package:dash_manager/src/screens/profile_frequency_preset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('presets use only published steps and round caps down', () {
    final steps = [2400, 1800, 1200, 339, 1800, 0, -1];
    expect(ProfileFrequencyPreset.performance.range(steps), [339, 2400]);
    expect(ProfileFrequencyPreset.balanced.range(steps), [339, 1800]);
    expect(ProfileFrequencyPreset.batteryFriendly.range(steps), [339, 1200]);
    expect(ProfileFrequencyPreset.balanced.range([338, 676, 988, 1300, 1612]), [
      338,
      988,
    ]);
    expect(ProfileFrequencyPreset.custom.range(steps), isNull);
    expect(steps, [2400, 1800, 1200, 339, 1800, 0, -1]);
  });

  test(
    'missing, single, and sparse steps never create a fabricated frequency',
    () {
      for (final preset in ProfileFrequencyPreset.values) {
        expect(preset.range([]), isNull);
        expect(preset.range([0, -10]), isNull);
        if (preset == ProfileFrequencyPreset.custom) continue;
        expect(preset.range([900]), [900, 900]);
        final range = preset.range([800, 900])!;
        expect(
          range,
          preset == ProfileFrequencyPreset.performance
              ? [800, 900]
              : [800, 800],
        );
      }
    },
  );
}
