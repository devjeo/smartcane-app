import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../a11y/semantics_helpers.dart';
import '../../services/location_describer.dart';
import '../../theme/app_colors.dart';

/// The cane's (or walker's) position in words, for guardians: place name,
/// online / out of date, when it was last updated, and two actions: open the
/// spot in a maps app (which can give accessible directions) and copy it.
///
/// A screen-reader user gets two stops: a live region with the place and
/// state (read when they change, not every second) and a plain line with the
/// "updated X ago" time.
class LocationSummaryCard extends StatefulWidget {
  final String name; // "Smart Cane", "The walker"
  final double? lat;
  final double? lng;
  final DateTime? updatedAt;
  final bool online;
  final bool stale; // the position is old (cane away, no signal)

  /// Optional extra row shown between the place text and the two buttons
  /// (the Track screen puts "You're 120 m away" here). It should be its own
  /// screen-reader stop (a SpeakGroup).
  final Widget? below;

  /// True when the same "updated X ago" fact is already spoken by another box
  /// on the screen (the Track screen's Location box). The visible line stays,
  /// but the screen reader skips it. Default false: it is its own stop.
  final bool updatedElsewhere;

  const LocationSummaryCard({
    super.key,
    required this.name,
    required this.lat,
    required this.lng,
    required this.updatedAt,
    required this.online,
    required this.stale,
    this.below,
    this.updatedElsewhere = false,
  });

  @override
  State<LocationSummaryCard> createState() => _LocationSummaryCardState();
}

class _LocationSummaryCardState extends State<LocationSummaryCard> {
  String? _place; // null = not looked up yet or not found
  bool _looking = false;
  bool _failed = false;

  /// False until the first street-name lookup has finished. The place text is
  /// only a live region (read aloud when it changes) AFTER that, so opening
  /// the screen does not read "Finding the street name" and then the answer.
  bool _settled = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _lookup();
    // Refreshes "updated X ago" (and re-checks the place) without any input.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() {});
      _lookup();
    });
  }

  @override
  void didUpdateWidget(covariant LocationSummaryCard old) {
    super.didUpdateWidget(old);
    if (old.lat != widget.lat || old.lng != widget.lng) _lookup();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _lookup() async {
    final lat = widget.lat, lng = widget.lng;
    if (lat == null || lng == null || _looking) return;
    _looking = true;
    // Rate limited: the describer reuses its answer unless the spot moved
    // more than ~50 m or the answer is older than 30 s.
    final p = await LocationDescriber.instance
        .describe(lat, lng, maxMoveM: 50, maxAge: const Duration(seconds: 30));
    _looking = false;
    if (!mounted) return;
    setState(() {
      if (p != null) _place = p;
      _failed = p == null && _place == null;
      _settled = true;
    });
  }

  String get _placeText {
    if (widget.lat == null || widget.lng == null) return 'No position yet';
    if (_place != null) return 'Near $_place';
    return _failed ? 'Street name not available' : 'Finding the street name';
  }

  String get _stateText {
    final who = widget.name;
    if (widget.lat == null) return '$who has not reported a position.';
    if (widget.stale) return '$who is ${widget.online ? 'online' : 'offline'}. The position may be out of date.';
    return '$who is ${widget.online ? 'online' : 'offline'}.';
  }

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inSeconds < 60) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  Uri get _mapsUri =>
      Uri.parse('https://www.google.com/maps/search/?api=1&query=${widget.lat},${widget.lng}');

  Future<void> _openMaps() async {
    final ok = await launchUrl(_mapsUri, mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No maps app could be opened.')));
    }
  }

  Future<void> _copy() async {
    final text = '${widget.name}: $_placeText. $_mapsUri';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    // A snack bar is announced by screen readers.
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Location copied. You can paste it into a message.')));
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.lat != null && widget.lng != null;
    final color = widget.stale || !widget.online ? AppColors.textSub : AppColors.textMain;
    final updated = widget.updatedAt == null ? null : 'Position updated ${_ago(widget.updatedAt!)}';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: _settled,
            container: true,
            label: '$_placeText. $_stateText',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_placeText,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
                const SizedBox(height: 2),
                Text(_stateText, style: const TextStyle(fontSize: 14, color: AppColors.textSub)),
              ],
            ),
          ),
          if (updated != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: widget.updatedElsewhere
                  ? ExcludeSemantics(
                      child: Text(updated,
                          style: const TextStyle(fontSize: 14, color: AppColors.textSub)))
                  : SpeakGroup(
                      label: 'Position updated ${Spoken.ago(widget.updatedAt)}',
                      child: Text(updated,
                          style: const TextStyle(fontSize: 14, color: AppColors.textSub)),
                    ),
            ),
          if (widget.below != null) ...[
            const SizedBox(height: 8),
            widget.below!,
          ],
          if (has) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: A11yButton(
                    label: 'Open in Maps',
                    hint: 'Opens this location in your maps app',
                    onTap: _openMaps,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: OutlinedButton.icon(
                        onPressed: _openMaps,
                        icon: const Icon(Icons.map_outlined, size: 20),
                        label: const Text('Open in Maps', style: TextStyle(fontSize: 14)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: A11yButton(
                    label: 'Copy location',
                    hint: 'Copies the address and map link so you can paste them in a message',
                    onTap: _copy,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: OutlinedButton.icon(
                        onPressed: _copy,
                        icon: const Icon(Icons.copy, size: 20),
                        label: const Text('Copy location', style: TextStyle(fontSize: 14)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
