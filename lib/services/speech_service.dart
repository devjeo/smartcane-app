import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences keys for the voice settings. They are shared between the
/// UI isolate (settings card) and the background service isolate (walk, SOS
/// and call speech), so every speak() re-reads them.
const String kTtsRatePref = 'tts_rate';
const String kTtsVolumePref = 'tts_volume';
const String kTtsLangPref = 'tts_lang';

/// One place that owns text-to-speech for the whole app.
///
/// Before this class, walk_runner, sos_ladder_runner and user_call_runner each
/// had their own FlutterTts with the language and rate hardcoded. Now they all
/// call [speak], and the cane user can change speed and volume in My Cane.
///
/// Each isolate gets its own instance (isolates do not share memory), which is
/// fine: the settings live in SharedPreferences and are re-read on every call.
class SpeechService {
  SpeechService._();
  static final SpeechService instance = SpeechService._();

  /// Defaults match what the app used before (rate 0.45, en-US, full volume).
  static const double defaultRate = 0.45;
  static const double defaultVolume = 1.0;
  static const String defaultLang = 'en-US';

  /// Range offered in the settings card.
  static const double minRate = 0.25;
  static const double maxRate = 0.75;

  final FlutterTts _tts = FlutterTts();
  bool _ready = false;

  double _rate = defaultRate;
  double _volume = defaultVolume;
  String _lang = defaultLang;

  Future<void> _loadPrefs() async {
    try {
      final p = await SharedPreferences.getInstance();
      // Another isolate may have written the value since we last looked.
      await p.reload();
      _rate = (p.getDouble(kTtsRatePref) ?? defaultRate).clamp(minRate, maxRate).toDouble();
      _volume = (p.getDouble(kTtsVolumePref) ?? defaultVolume).clamp(0.2, 1.0).toDouble();
      _lang = p.getString(kTtsLangPref) ?? defaultLang;
    } catch (_) {
      // Keep the last known values.
    }
  }

  Future<void> _apply() async {
    if (!_ready) {
      _ready = true;
      try {
        // Speak as navigation guidance (own audio usage, not "media").
        // Not available in every flutter_tts version, so never let it fail.
        await _tts.setAudioAttributesForNavigation();
      } catch (_) {}
    }
    try {
      await _tts.setLanguage(_lang);
    } catch (_) {}
    await _tts.setSpeechRate(_rate);
    await _tts.setVolume(_volume);
  }

  /// Speaks [text]. A new call replaces whatever is still being spoken
  /// (flutter_tts default queue mode on Android), so cues never pile up.
  /// Never throws: speech must not break navigation or an emergency call.
  Future<void> speak(String text) async {
    if (text.isEmpty) return;
    try {
      await _loadPrefs();
      await _apply();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  // ---- settings (used by the My Cane voice card, UI isolate) ----

  static Future<double> loadRate() async {
    final p = await SharedPreferences.getInstance();
    return (p.getDouble(kTtsRatePref) ?? defaultRate).clamp(minRate, maxRate).toDouble();
  }

  static Future<double> loadVolume() async {
    final p = await SharedPreferences.getInstance();
    return (p.getDouble(kTtsVolumePref) ?? defaultVolume).clamp(0.2, 1.0).toDouble();
  }

  static Future<void> saveRate(double v) async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble(kTtsRatePref, v);
  }

  static Future<void> saveVolume(double v) async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble(kTtsVolumePref, v);
  }
}
