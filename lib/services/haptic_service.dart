import 'package:vibration/vibration.dart';

import 'nav_engine.dart' show Haptic;

/// Vibration cues for the cane user, played from the BACKGROUND service so
/// they keep working with the screen off.
///
/// The old code asked the UI isolate to call `HapticFeedback.*` when a cue
/// arrived. That only works while the app is on screen, and it follows the
/// system "touch vibration" setting, which many people turn off. Here we use
/// the phone's vibrator directly with patterns that feel different from each
/// other, so a turn, an arrival and a warning can be told apart by touch.
///
/// Pattern format (Android): [wait, buzz, wait, buzz, ...] in milliseconds.
///
///   light  one short tap            "Back on the route", small confirmations
///   turn   two firm pulses          a turn is coming
///   arrive three long pulses        you have arrived
///   warn   three quick, one long    off route / weak GPS / wrong way
class HapticService {
  HapticService._();
  static final HapticService instance = HapticService._();

  static const Map<Haptic, List<int>> patterns = {
    Haptic.light: [0, 120],
    Haptic.turn: [0, 250, 150, 250],
    Haptic.arrive: [0, 400, 200, 400, 200, 400],
    Haptic.warn: [0, 80, 80, 80, 80, 80, 200, 500],
  };

  bool? _hasVibrator;

  /// Plays the pattern for [h]. Never throws (a missing vibrator, or a phone
  /// that refuses, must not stop guidance).
  Future<void> play(Haptic h) async {
    final pattern = patterns[h];
    if (pattern == null) return; // Haptic.none
    try {
      _hasVibrator ??= await Vibration.hasVibrator() ?? false;
      if (_hasVibrator != true) return;
      // Cancel a pattern still playing so cues do not run into each other.
      await Vibration.cancel();
      await Vibration.vibrate(pattern: pattern);
    } catch (_) {}
  }
}
