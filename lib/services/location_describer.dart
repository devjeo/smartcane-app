import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/geo_point.dart';
import 'geo_utils.dart';
import 'nav_engine.dart' show spokenDistance;
import 'supabase_service.dart';

/// Turns a position into words ("Main Street, Springfield") so location is
/// never available only as a pin on a map.
///
/// Uses the Google Geocoding API (same key as the dashboard address) and
/// remembers the last answer, so asking again from the same spot, or too
/// soon, costs nothing. UI isolate only.
class LocationDescriber {
  LocationDescriber._();
  static final LocationDescriber instance = LocationDescriber._();

  GeoPoint? _lastPoint;
  DateTime? _lastAt;
  String? _lastText;

  /// The place name for [lat],[lng], or null when it cannot be found (no
  /// network, no result). Reuses the previous answer when the position moved
  /// less than [maxMoveM] metres and the answer is younger than [maxAge].
  Future<String?> describe(
    double lat,
    double lng, {
    double maxMoveM = 30,
    Duration maxAge = const Duration(seconds: 60),
  }) async {
    final here = GeoPoint(lat, lng);
    final lp = _lastPoint, la = _lastAt, lt = _lastText;
    if (lp != null && la != null && lt != null) {
      final fresh = DateTime.now().difference(la) < maxAge;
      if (fresh && distanceM(lp, here) < maxMoveM) return lt;
    }
    try {
      final uri = Uri.parse('https://maps.googleapis.com/maps/api/geocode/json'
          '?latlng=$lat,$lng&key=${SupabaseService.googleApiKey}');
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      final text = parse(jsonDecode(response.body));
      if (text == null) return lt != null && lp != null && distanceM(lp, here) < 100 ? lt : null;
      _lastPoint = here;
      _lastAt = DateTime.now();
      _lastText = text;
      return text;
    } catch (_) {
      // Offline: an answer for a spot within 100 m is still useful.
      if (lt != null && lp != null && distanceM(lp, here) < 100) return lt;
      return null;
    }
  }

  /// Picks "12 Main Street, Springfield" out of a Geocoding API response.
  /// Public and pure so it can be unit tested.
  static String? parse(dynamic data) {
    if (data is! Map) return null;
    final results = data['results'];
    if (results is! List || results.isEmpty) return null;

    List comps(dynamic r) => (r is Map && r['address_components'] is List) ? r['address_components'] as List : const [];
    String? pick(List cs, List<String> types) {
      for (final t in types) {
        for (final c in cs) {
          if (c is Map && c['types'] is List && (c['types'] as List).contains(t)) {
            final n = c['long_name']?.toString();
            if (n != null && n.isNotEmpty) return n;
          }
        }
      }
      return null;
    }

    // Prefer the first result that actually names a street.
    dynamic best = results.first;
    for (final r in results) {
      if (pick(comps(r), ['route']) != null) {
        best = r;
        break;
      }
    }
    final cs = comps(best);
    final number = pick(cs, ['street_number']);
    final route = pick(cs, ['route']);
    final area = pick(cs, ['sublocality_level_1', 'sublocality', 'neighborhood', 'locality']);

    final street = route == null ? null : (number == null ? route : '$number $route');
    final parts = [if (street != null) street, if (area != null) area];
    if (parts.isNotEmpty) return parts.join(', ');
    final formatted = (best is Map ? best['formatted_address'] : null)?.toString();
    if (formatted == null || formatted.isEmpty) return null;
    return formatted.split(',').take(2).join(',').trim();
  }
}

/// "north-east" for a compass bearing (0 = north, 90 = east).
String compassWords(double deg) {
  const names = [
    'north', 'north-east', 'east', 'south-east', 'south', 'south-west', 'west', 'north-west',
  ];
  final i = (((deg % 360) + 360) % 360 / 45).round() % 8;
  return names[i];
}

/// "120 meters north-east of you" (the cane relative to the guardian).
String directionWords(GeoPoint from, GeoPoint to) {
  final d = distanceM(from, to);
  if (d < 25) return 'right here with you';
  return '${spokenDistance(d)} ${compassWords(bearingDeg(from, to))} of you';
}
