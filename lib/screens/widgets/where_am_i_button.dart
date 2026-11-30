import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../models/geo_point.dart';
import '../../services/location_describer.dart';
import '../../services/speech_service.dart';
import '../../theme/app_colors.dart';

/// "Where am I?" button for the cane user. Says (and shows) the street or
/// area they are in, plus anything the caller adds (distance left on a walk).
///
/// With a screen reader on, the answer is a live region and TalkBack reads
/// it; otherwise the app's own voice speaks it (never both, so it is not
/// said twice).
class WhereAmIButton extends StatefulWidget {
  /// Position the caller already has (the walk's last fix). Null: ask the GPS.
  final GeoPoint? Function()? knownPosition;

  /// Compass heading in degrees, if known and meaningful.
  final double? Function()? headingDeg;

  /// Extra sentence appended to the answer, e.g. "300 meters to the end."
  final String Function()? extra;

  const WhereAmIButton({super.key, this.knownPosition, this.headingDeg, this.extra});

  @override
  State<WhereAmIButton> createState() => _WhereAmIButtonState();
}

class _WhereAmIButtonState extends State<WhereAmIButton> {
  bool _busy = false;
  String? _answer;

  Future<GeoPoint?> _position() async {
    final known = widget.knownPosition?.call();
    if (known != null) return known;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      ).timeout(const Duration(seconds: 8));
      return GeoPoint(p.latitude, p.longitude);
    } catch (_) {
      final p = await Geolocator.getLastKnownPosition();
      return p == null ? null : GeoPoint(p.latitude, p.longitude);
    }
  }

  Future<void> _ask() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _answer = 'Finding where you are.';
    });
    String text;
    try {
      final pos = await _position();
      if (pos == null) {
        text = 'I cannot find your position. Check that location is on and allowed.';
      } else {
        final place = await LocationDescriber.instance.describe(pos.lat, pos.lng);
        final heading = widget.headingDeg?.call();
        text = place == null
            ? 'I found your position but not the street name. Check your internet connection.'
            : 'You are near $place.';
        if (place != null && heading != null) text += ' You are heading ${compassWords(heading)}.';
        final extra = widget.extra?.call();
        if (extra != null && extra.isNotEmpty) text += ' $extra';
      }
    } catch (_) {
      text = 'I could not work out where you are.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _answer = text;
    });
    // Screen reader on: the live region below is read by it. Otherwise speak.
    if (!MediaQuery.of(context).accessibleNavigation) {
      SpeechService.instance.speak(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _ask,
            icon: const Icon(Icons.place),
            label: const Text('Where am I?', style: TextStyle(fontSize: 17)),
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ),
        if (_answer != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              container: true,
              child: Text(_answer!,
                  style: const TextStyle(fontSize: 16, color: AppColors.textMain, height: 1.4)),
            ),
          ),
      ],
    );
  }
}
