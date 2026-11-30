import 'package:shared_preferences/shared_preferences.dart';

/// Tells the background service whether a screen reader (TalkBack) is
/// reading the walk screen RIGHT NOW, so walking guidance is not spoken twice
/// (once by our own text-to-speech and once by TalkBack) and does not talk
/// over it.
///
/// How it works: the walk screen (UI isolate) writes a timestamp every
/// [beat] while it is on screen, in front, and a screen reader is on. The
/// background service treats the screen reader as present only if that
/// timestamp is newer than [maxAge]. Anything that goes wrong (screen off,
/// app backgrounded, UI killed, crash) lets the timestamp go stale, and the
/// service goes back to speaking with its own voice. Guidance can therefore
/// be delayed by at most [maxAge], never lost.
class ScreenReaderPresence {
  ScreenReaderPresence._();

  static const String _key = 'screen_reader_seen_ms';

  /// How often the screen refreshes the timestamp.
  static const Duration beat = Duration(seconds: 2);

  /// The service ignores a timestamp older than this.
  static const Duration maxAge = Duration(seconds: 5);

  /// UI isolate: "a screen reader is reading this screen now".
  static Future<void> markPresent() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_key, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  /// UI isolate: "no longer" (screen left, app backgrounded, screen reader
  /// turned off). Takes effect immediately instead of after [maxAge].
  static Future<void> markAbsent() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_key, 0);
    } catch (_) {}
  }

  /// Background isolate: is a screen reader reading the walk screen now?
  static Future<bool> isPresent() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload(); // the value is written by another isolate
      final t = p.getInt(_key) ?? 0;
      if (t == 0) return false;
      final age = DateTime.now().millisecondsSinceEpoch - t;
      return age >= 0 && age <= maxAge.inMilliseconds;
    } catch (_) {
      return false; // when unsure, speak
    }
  }
}
