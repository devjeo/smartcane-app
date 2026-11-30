import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;

/// Small wrappers so every screen makes the same accessibility choices.
/// See docs/accessibility.md for when to use which.

/// Text that a screen reader says by itself when it changes (a status, an
/// error, a result). Use it for EVENTS ("GPS signal is weak", "Linking..."),
/// not for values that change every few seconds (a distance counter).
class LiveText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  const LiveText(this.text, {super.key, this.style, this.textAlign});

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        container: true,
        child: Text(text, style: style, textAlign: textAlign),
      );
}

/// Gives a tappable [child] (usually an InkWell with an icon) one spoken
/// name and the button role. The inner icon and text are hidden from the
/// reader so nothing is read twice. Keep the tap target at least 48x48.
class A11yButton extends StatelessWidget {
  final String label;
  final String? hint;
  final bool enabled;

  /// For choice chips / tabs: true = selected, false = not selected, null =
  /// not a selectable thing. TalkBack says "selected" for true.
  final bool? selected;
  final VoidCallback? onTap;
  final Widget child;
  const A11yButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.hint,
    this.enabled = true,
    this.selected,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        container: true, // its own stop, never merged into a parent box
        button: true,
        enabled: enabled && onTap != null,
        selected: selected,
        label: label,
        hint: hint,
        excludeSemantics: true,
        onTap: enabled ? onTap : null,
        child: child,
      );
}

/// One tab of a custom tab bar: "Home, tab 1 of 3", selected state.
class A11yTab extends StatelessWidget {
  final String label;
  final int index; // zero based
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  const A11yTab({
    super.key,
    required this.label,
    required this.index,
    required this.count,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        container: true,
        excludeSemantics: true,
        label: '$label, tab ${index + 1} of $count',
        onTap: onTap,
        child: child,
      );
}

// ---------------------------------------------------------------------------
// TalkBack reading plan, step 1 (see SMARTCANE_TALKBACK_READING_PLAN.md)
//
// Rule of thumb: one box on screen = one stop in TalkBack, and each stop says
// WHAT it is and its VALUE ("Battery 85 percent", not "85%").
// The spoken label may differ from the visible text, but it must still
// contain the visible words so Voice Access ("tap Open in Maps") keeps working.
// ---------------------------------------------------------------------------

/// Makes a whole on-screen box ONE stop with one spoken sentence.
///
/// Everything inside [child] (texts, icons, avatars, dots) is hidden from the
/// screen reader, so nothing is read twice or as loose pieces.
///
/// Important: because the inside is hidden, **never put another button inside
/// a SpeakGroup**. Keep buttons next to the group, as separate stops.
/// If the box is tappable, pass [onTap] so the stop is announced as a button
/// and can be activated; if it is not tappable, leave [onTap] null.
class SpeakGroup extends StatelessWidget {
  final String label;
  final String? hint;
  final VoidCallback? onTap;

  /// True only for the one box on a screen that should be announced when its
  /// text changes (e.g. the location summary). Keep it rare and rate-limited.
  final bool liveRegion;

  /// A heading (screen title or section title): TalkBack users can jump
  /// between headings, so a long screen becomes quick to move through.
  final bool header;

  /// For an on/off row (a Switch with its text). Non-null = announced as a
  /// switch with this state, and [onTap] should flip it.
  final bool? toggled;
  final Widget child;

  const SpeakGroup({
    super.key,
    required this.label,
    required this.child,
    this.hint,
    this.onTap,
    this.liveRegion = false,
    this.header = false,
    this.toggled,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: label,
        hint: hint,
        header: header,
        toggled: toggled,
        button: onTap != null && toggled == null,
        onTap: onTap,
        liveRegion: liveRegion,
        excludeSemantics: true,
        child: child,
      );
}

/// Marks a title as a heading without changing what it says. Use it for the
/// screen title and for section titles ("ACCOUNT", "SAFETY ZONES").
class A11yHeading extends StatelessWidget {
  final String? label; // null = say the child's own text
  final Widget child;
  const A11yHeading({super.key, required this.child, this.label});

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        container: true,
        label: label,
        child: child,
      );
}

/// A button with a spoken name, a hint ("what happens on double tap"), a
/// tooltip (long press / mouse hover) and a tap area of at least
/// [minSize] x [minSize] for the screen reader's focus box.
///
/// Typical use is an icon-only button:
/// ```dart
/// SpeakButton(
///   label: 'Settings for ${device.name}',
///   hint: "Opens this cane's settings",
///   onTap: onSettings,
///   child: const Icon(Ionicons.settings_outline),
/// )
/// ```
/// [child] should draw the visuals only. The helper handles the semantics,
/// but it does not add a touch ripple: if the child is a plain icon, wrap it
/// in an `InkWell` (or use an `IconButton`) with `onTap` as before, and make
/// that touch area at least 48x48 too.
class SpeakButton extends StatelessWidget {
  final String label;
  final String? hint;

  /// Defaults to [label].
  final String? tooltip;
  final VoidCallback? onTap;

  /// For on/off buttons ("Follow the cane, on"). Null = not a toggle.
  final bool? toggled;
  final double minSize;
  final Widget child;

  const SpeakButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.hint,
    this.tooltip,
    this.toggled,
    this.minSize = 48,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        container: true, // its own stop, never merged into a parent box
        button: true,
        enabled: onTap != null,
        label: label,
        hint: hint,
        toggled: toggled,
        onTap: onTap,
        excludeSemantics: true,
        child: Tooltip(
          message: tooltip ?? label,
          excludeFromSemantics: true, // the Semantics above already speaks
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: minSize, minHeight: minSize),
            child: Center(widthFactor: 1, heightFactor: 1, child: child),
          ),
        ),
      );
}

/// Sets where a block is read in the swipe order (lower numbers first).
///
/// Without this, Flutter orders stops by their position on screen, which jumps
/// around when things overlap (a name next to a badge, chips over a map).
///
/// Limits to remember:
/// * It only orders SIBLINGS (children of the same parent). Stops that live in
///   different branches of the widget tree cannot be interleaved, so keep a
///   screen to a few top-level blocks (e.g. back button, panel, tools, map)
///   and let the normal top-to-bottom order work inside a block.
/// * Give every sibling a key, or none. Mixing keyed and unkeyed siblings
///   makes the unkeyed ones read first.
class ReadOrder extends StatelessWidget {
  final double order;
  final Widget child;
  const ReadOrder(this.order, {super.key, required this.child});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        sortKey: OrdinalSortKey(order),
        child: child,
      );
}

/// Optional spoken replacements for what the cane reports in
/// `devices.activity_status`, keyed by the lower-case value with spaces
/// (e.g. `'stationary'`). Empty on purpose: the cleaned-up value is spoken as
/// it is ("stationary", "walking") until someone confirms every value the
/// cane can send. Add entries here, e.g. `'idle': 'not moving'`.
const Map<String, String> kActivitySpeech = {};

/// Words for values, so every screen says them the same way.
class Spoken {
  Spoken._();

  static String _plural(int n, String unit) => n == 1 ? '1 $unit' : '$n ${unit}s';

  /// "Battery 85 percent", "Battery 12 percent, low", or "Battery unknown".
  /// Pass `lowAt: kLowBatteryPercent` so "low" matches the rest of the app.
  static String battery(int? percent, {int lowAt = 20}) {
    if (percent == null) return 'Battery unknown';
    final p = percent < 0 ? 0 : (percent > 100 ? 100 : percent);
    return 'Battery $p percent${p <= lowAt ? ', low' : ''}';
  }

  /// The activity value alone, for use inside a sentence: "stationary",
  /// "walking". Null when the cane has not reported one.
  static String? activityValue(String? raw) {
    final s = raw?.trim().toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), ' ');
    if (s == null || s.isEmpty) return null;
    return kActivitySpeech[s] ?? s;
  }

  /// "Current status: stationary" (or "...: unknown").
  static String activity(String? raw) => 'Current status: ${activityValue(raw) ?? 'unknown'}';

  /// "just now", "1 minute ago", "5 minutes ago", "2 hours ago", "3 days ago",
  /// or "not available". [now] exists only so tests can fix the clock.
  static String ago(DateTime? t, {DateTime? now}) {
    if (t == null) return 'not available';
    final d = (now ?? DateTime.now()).difference(t);
    if (d.inSeconds < 60) return 'just now'; // also covers a clock a bit ahead
    if (d.inMinutes < 60) return '${_plural(d.inMinutes, 'minute')} ago';
    if (d.inHours < 24) return '${_plural(d.inHours, 'hour')} ago';
    return '${_plural(d.inDays, 'day')} ago';
  }

  /// "Location last updated 2 minutes ago" or "Location not available".
  static String locationUpdated(DateTime? t, {DateTime? now}) =>
      t == null ? 'Location not available' : 'Location last updated ${ago(t, now: now)}';

  /// "Cane name: Dangerous". The prefix tells the listener it is a name, not
  /// a warning or a status.
  static String caneName(String? name) {
    final n = name?.trim();
    return 'Cane name: ${n == null || n.isEmpty ? 'Smart Cane' : n}';
  }

  /// "4 8 2 9 1 3": a code spoken one character at a time, so TalkBack does
  /// not read 482913 as "four hundred eighty-two thousand...".
  static String spelled(String code) => code.trim().split('').join(' ');

  /// "1 log", "3 logs".
  static String count(int n, String singular, [String? plural]) =>
      '$n ${n == 1 ? singular : (plural ?? '${singular}s')}';

  /// Joins parts into one spoken paragraph: skips empty / null parts and
  /// makes sure each part ends with a full stop, so the reader pauses.
  static String join(Iterable<String?> parts) {
    final out = <String>[];
    for (final p in parts) {
      final t = p?.trim();
      if (t == null || t.isEmpty) continue;
      final ends = t.endsWith('.') || t.endsWith('!') || t.endsWith('?');
      out.add(ends ? t : '$t.');
    }
    return out.join(' ');
  }
}
