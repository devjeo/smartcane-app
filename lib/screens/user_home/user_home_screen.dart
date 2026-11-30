import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/background_location_service.dart'
    show restartBackgroundTracking, kServiceHasMicPref, kServiceHasCamPref;
import '../../a11y/semantics_helpers.dart';
import '../../models/device_model.dart';
import '../dashboard/home_urgency.dart' show kLowBatteryPercent;
import '../../services/main_tab_controller.dart';
import '../../services/supabase_service.dart';
import '../../theme/app_colors.dart';
import '../widgets/where_am_i_button.dart';
import 'voice_settings_card.dart';

/// "My Cane" tab: shown to accounts that CARRY a cane (share role 'user').
/// Shows the cane(s) they carry and a readiness checklist for this phone,
/// because this phone is the one that reports the cane's location (and,
/// from Phase 4, places the emergency call).
class UserHomeScreen extends StatefulWidget {
  const UserHomeScreen({super.key});

  @override
  State<UserHomeScreen> createState() => _UserHomeScreenState();
}

class _UserHomeScreenState extends State<UserHomeScreen> with WidgetsBindingObserver {
  final _db = SupabaseService.instance;

  List<Map<String, dynamic>> _canes = [];
  bool _loading = true;
  String? _loadError;
  Timer? _poll;

  LocationPermission? _loc;
  PermissionStatus? _notif;
  PermissionStatus? _mic;
  PermissionStatus? _cam;
  PermissionStatus? _batt;
  bool _svcRunning = false;
  bool _svcHasMic = false;
  bool _svcHasCam = false;
  DateTime? _lastPing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshAll();
    // keep Online/Offline and battery fresh
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _loadCanes());
    MainTabController.rolesChanged.addListener(_loadCanes);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MainTabController.rolesChanged.removeListener(_loadCanes);
    _poll?.cancel();
    super.dispose();
  }

  // Coming back from the system settings screen -> re-check permissions.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadPerms();
  }

  Future<void> _refreshAll() async {
    await Future.wait([_loadCanes(), _loadPerms()]);
  }

  Future<void> _loadCanes() async {
    try {
      final canes = await _db.fetchMyUserCanes();
      final running = await FlutterBackgroundService().isRunning();
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final hasMic = prefs.getBool(kServiceHasMicPref) ?? false;
      final hasCam = prefs.getBool(kServiceHasCamPref) ?? false;
      final pings = canes.isEmpty
          ? <String, DateTime>{}
          : await _db.fetchLastPhonePings(canes.map((c) => c['id'].toString()).toList());
      DateTime? newest;
      for (final t in pings.values) {
        if (newest == null || t.isAfter(newest)) newest = t;
      }
      if (!mounted) return;
      setState(() {
        _svcRunning = running;
        _svcHasMic = hasMic;
        _svcHasCam = hasCam;
        _lastPing = newest;
        _canes = canes;
        _loading = false;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not load your cane.';
      });
    }
  }

  Future<void> _loadPerms() async {
    try {
      final loc = await Geolocator.checkPermission();
      final notif = await Permission.notification.status;
      final mic = await Permission.microphone.status;
      final cam = await Permission.camera.status;
      final batt = await Permission.ignoreBatteryOptimizations.status;
      if (!mounted) return;
      setState(() {
        _loc = loc;
        _notif = notif;
        _mic = mic;
        _cam = cam;
        _batt = batt;
      });

      // The tracking service must carry the microphone type to keep the mic
      // in the background. If mic was granted after it started, restart it
      // (the app is visible right now, which Android requires).
      if ((mic.isGranted || cam.isGranted) && _canes.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        final needMic = mic.isGranted && !(prefs.getBool(kServiceHasMicPref) ?? false);
        final needCam = cam.isGranted && !(prefs.getBool(kServiceHasCamPref) ?? false);
        if (needMic || needCam) {
          await restartBackgroundTracking();
        }
      }
    } catch (_) {}
  }

  // ---- fixes ----
  Future<void> _fixLocation() async {
    if (_loc == LocationPermission.denied) {
      await Geolocator.requestPermission();
    } else {
      await Geolocator.openAppSettings();
    }
    await _loadPerms();
  }

  Future<void> _fixPermission(Permission p, PermissionStatus? current) async {
    if (current?.isPermanentlyDenied == true) {
      await openAppSettings();
    } else {
      await p.request();
    }
    await _loadPerms();
  }

  // ---- readiness ----

  /// The five phone checks, in the order they are shown.
  List<_Check> _checks() {
    final locOk = _loc == LocationPermission.always;
    final locPartial = _loc == LocationPermission.whileInUse;
    return [
      _Check(
        title: 'Location: allow all the time',
        okText: 'Your location is shared even when the screen is off.',
        fixText: locPartial
            ? 'Currently "only while using the app". Choose "Allow all the time".'
            : 'Needed so your guardian can see where the cane is.',
        ok: locOk,
        known: _loc != null,
        onFix: _fixLocation,
      ),
      _Check(
        title: 'Notifications',
        okText: 'You will see the app\'s status.',
        fixText: 'Needed for the background service notification.',
        ok: _notif?.isGranted == true,
        known: _notif != null,
        onFix: () => _fixPermission(Permission.notification, _notif),
      ),
      _Check(
        title: 'Microphone',
        okText: 'Ready for emergency calls to your guardian.',
        fixText: 'Needed so you can talk to your guardian in an emergency call.',
        ok: _mic?.isGranted == true,
        known: _mic != null,
        onFix: () => _fixPermission(Permission.microphone, _mic),
      ),
      _Check(
        title: 'Camera (for live video)',
        okText: 'Ready to share your camera if your guardian asks.',
        fixText: 'Needed only for live video. Voice calls work without it.',
        ok: _cam?.isGranted == true,
        known: _cam != null,
        onFix: () => _fixPermission(Permission.camera, _cam),
      ),
      _Check(
        title: 'Battery: unrestricted',
        okText: 'Android will not put the app to sleep.',
        fixText: 'Without this, Android may stop the app in the background.',
        ok: _batt?.isGranted == true,
        known: _batt != null,
        onFix: () => _fixPermission(Permission.ignoreBatteryOptimizations, _batt),
      ),
    ];
  }

  /// (ok, detail). ON only when an SOS could really start a call.
  (bool, String) _protection() {
    if (_mic?.isGranted != true) {
      return (false, 'Microphone permission is missing. Tap Fix on Microphone below.');
    }
    if (!_svcRunning) {
      return (false,
          'The background service is not running. Keep this app open for a moment, or restart your phone and open SmartCane once.');
    }
    if (!_svcHasMic) {
      return (false,
          'The service started before the microphone was allowed. It is restarting; keep this screen open.');
    }
    final anyOnline = _canes.any((c) {
      final raw = c['last_seen_at'] as String?;
      final t = raw != null ? DateTime.tryParse(raw) : null;
      return t != null && DateTime.now().difference(t) < DeviceModel.onlineWindow;
    });
    if (anyOnline) {
      final stale = _lastPing == null ||
          DateTime.now().difference(_lastPing!) > const Duration(minutes: 2);
      if (stale) {
        return (false,
            'This phone has not reported its location for over 2 minutes. Check location "Allow all the time" and battery settings below.');
      }
    }
    return (true,
        anyOnline
            ? 'An SOS will call your guardian, even with the screen off.'
            : 'Ready. Waiting for your cane to come online.');
  }

  // ---- UI ----
  @override
  Widget build(BuildContext context) {
    final checks = _checks();
    final failing = checks.where((c) => c.known && !c.ok).toList();
    final allKnown = checks.every((c) => c.known);
    final showStatus = !_loading && _loadError == null && _canes.isNotEmpty;

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
          children: [
            const Text('My Cane',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: AppColors.textMain)),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_loadError != null)
              _notice(_loadError!, AppColors.alert,
                  actionLabel: 'Try again', onAction: () {
                setState(() => _loading = true);
                _refreshAll();
              })
            else if (_canes.isEmpty)
              _notice('You are not linked to any cane yet. You can link one from Account.',
                  AppColors.textSub,
                  actionLabel: 'Go to Account',
                  onAction: () => MainTabController.instance.showTab(AppTab.account))
            else ...[
              if (showStatus) _statusCard(failing.length, allKnown),
              for (final c in _canes) _caneCard(c),
            ],

            const SizedBox(height: 8),
            if (!_loading && _loadError == null && _canes.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(bottom: 14),
                child: WhereAmIButton(),
              ),
              const VoiceSettingsCard(),
            ],
            _readinessSection(checks, failing, allKnown),
          ],
        ),
      ),
    );
  }

  /// U1 "You're all set" (green) or U2 "N things to fix" (amber).
  Widget _statusCard(int failingCount, bool allKnown) {
    final (protectionOk, detail) = _protection();

    late final Color color;
    late final IconData icon;
    late final String title;
    late final String body;

    if (!allKnown) {
      color = AppColors.offline;
      icon = Icons.hourglass_empty;
      title = 'Checking your phone…';
      body = 'One moment.';
    } else if (protectionOk && failingCount == 0) {
      color = AppColors.success;
      icon = Icons.verified_user;
      title = 'You\'re all set';
      body = detail;
    } else {
      final n = failingCount == 0 ? 1 : failingCount;
      color = AppColors.warning;
      icon = Icons.gpp_maybe;
      title = n == 1 ? '1 thing to fix' : '$n things to fix';
      body = protectionOk ? 'Fix the items below so your phone keeps working with the screen off.' : detail;
    }

    return Semantics(
      container: true,
      liveRegion: true,
      label: '$title. $body',
      child: ExcludeSemantics(
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: color.withOpacity(0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color.withOpacity(0.5)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 34),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
                    const SizedBox(height: 4),
                    Text(body,
                        style: const TextStyle(fontSize: 14, color: AppColors.textMain, height: 1.4)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A message card. It is a live region, so a screen reader says it when it
  /// appears, and it can carry a real button (pull-to-refresh is a gesture a
  /// screen-reader user cannot rely on).
  Widget _notice(String text, Color color, {String? actionLabel, VoidCallback? onAction}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              container: true,
              child: Text(text, style: TextStyle(fontSize: 14, color: color)),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: OutlinedButton(
                  onPressed: onAction,
                  child: Text(actionLabel, style: const TextStyle(fontSize: 15)),
                ),
              ),
            ],
          ],
        ),
      );

  /// Cane name, guardian, Online/Offline, battery, and the one main button.
  /// Nothing about alerts or logs.
  Widget _caneCard(Map<String, dynamic> c) {
    final lastSeenRaw = c['last_seen_at'] as String?;
    final lastSeen = lastSeenRaw != null ? DateTime.tryParse(lastSeenRaw) : null;
    final online = lastSeen != null &&
        DateTime.now().difference(lastSeen) < DeviceModel.onlineWindow;
    final battery = c['battery_level'] as int? ?? 0;
    final guardian = (c['guardian'] as Map?)?['full_name'] as String?;
    final guardianText = guardian?.trim().isNotEmpty == true ? guardian!.trim() : 'unknown';
    final color = online ? AppColors.online : AppColors.offline;
    final name = c['name'] as String? ?? 'Smart Cane';
    final spoken = Spoken.join([
      Spoken.caneName(name),
      online ? 'Online' : 'Offline',
      online ? Spoken.battery(battery, lowAt: kLowBatteryPercent) : 'Battery unknown',
      'Guardian: $guardianText',
    ]);

    return Container(
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpeakGroup(
            label: spoken,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
          Row(
            children: [
              ExcludeSemantics(child: Icon(Icons.directions_walk, size: 30, color: color)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(name,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(online ? 'Online' : 'Offline',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(online ? Icons.battery_charging_full : Icons.battery_unknown,
                  size: 18, color: color),
              const SizedBox(width: 6),
              Text(online ? '$battery%' : 'Battery unknown',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
              const SizedBox(width: 18),
              const Icon(Icons.shield_outlined, size: 18, color: AppColors.textSub),
              const SizedBox(width: 6),
              Flexible(
                child: Text('Guardian: $guardianText',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, color: AppColors.textMain)),
              ),
            ],
          ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            button: true,
            label: 'Start a walk with $name',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56, minWidth: double.infinity),
              child: ElevatedButton.icon(
                onPressed: () => Navigator.of(context).pushNamed('/routes', arguments: {
                  'id': c['id'].toString(),
                  'name': c['name'] as String?,
                }),
                icon: const Icon(Icons.directions_walk, size: 24, color: Colors.white),
                label: const Text('Start a walk',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.white)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Everything fine: one line. Otherwise only the failing rows, each with Fix.
  Widget _readinessSection(List<_Check> checks, List<_Check> failing, bool allKnown) {
    if (!allKnown) return const SizedBox.shrink();

    if (failing.isEmpty) {
      final label = '${checks.length} of ${checks.length} phone checks passed';
      return Semantics(
        label: label,
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              const Icon(Icons.check_circle, color: AppColors.success, size: 22),
              const SizedBox(width: 10),
              Text('${checks.length} of ${checks.length} ✓  Phone ready',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textMain)),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${checks.length - failing.length} of ${checks.length} ready',
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textMain)),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              for (var i = 0; i < failing.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppColors.border),
                _CheckRow(check: failing[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        _samsungTip(),
      ],
    );
  }

  Widget _samsungTip() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: const Text(
          'Samsung phones: also open Settings > Battery > Background usage limits and make sure SmartCane is '
          'not in "Sleeping apps" or "Deep sleeping apps". On other brands, look for "Autostart" or '
          '"Battery saver" and allow SmartCane.',
          style: TextStyle(fontSize: 14, color: Color(0xFF92400E), height: 1.5),
        ),
      );
}

class _Check {
  final String title;
  final String okText;
  final String fixText;
  final bool ok;
  final bool known;
  final VoidCallback onFix;

  const _Check({
    required this.title,
    required this.okText,
    required this.fixText,
    required this.ok,
    required this.known,
    required this.onFix,
  });
}

/// One failing check with a large Fix button (min 48 px tall).
class _CheckRow extends StatelessWidget {
  final _Check check;
  const _CheckRow({required this.check});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.warning, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(check.title,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textMain)),
                const SizedBox(height: 2),
                Text(check.fixText,
                    style: const TextStyle(fontSize: 14, color: AppColors.textSub, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: 'Fix ${check.title}',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: FilledButton(
                onPressed: check.onFix,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.warning,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Fix',
                    style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
