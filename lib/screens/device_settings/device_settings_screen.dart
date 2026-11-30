import 'dart:math';
import 'package:flutter/material.dart';
import '../../a11y/semantics_helpers.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/supabase_service.dart';
import '../scan_user_qr/scan_user_qr_screen.dart';

class _Colors {
  static const bg = Color(0xFFF8FAFC);
  static const card = Color(0xFFFFFFFF);
  static const textMain = Color(0xFF1E293B);
  static const textSub = Color(0xFF475569);
  static const border = Color(0xFFE2E8F0);
  static const primary = Color(0xFF0062CC);
  static const alert = Color(0xFFB91C1C);
  static const success = Color(0xFF157A39);
}

/// Route arguments: { 'id': String, 'name': String?, 'lat': double?, 'lng': double? }
class DeviceSettingsScreen extends StatefulWidget {
  final String id;
  final String? name;
  final double? lat;
  final double? lng;

  const DeviceSettingsScreen({super.key, required this.id, this.name, this.lat, this.lng});

  @override
  State<DeviceSettingsScreen> createState() => _DeviceSettingsScreenState();
}

class _DeviceSettingsScreenState extends State<DeviceSettingsScreen> {
  bool _isDeleteModalVisible = false;
  bool _lightMode = false;
  bool _geofencing = true;
  bool _isUnpairing = false;
  String? _activeShareCode;
  bool _hasUser = false;
  // Solo cane: the owner is both guardian and cane user, so there is nobody
  // to link, replace, swap with or unlink.
  bool _isSolo = false;
  String _caneUserName = '';
  bool _roleBusy = false;
  // False until the first fetchCaneUser() answers, so the summary card shows
  // "Checking..." instead of a wrong "None" / "Guardian" for a moment.
  bool _roleLoaded = false;
  bool _roleFailed = false;

  final _dbService = SupabaseService.instance;

  String get _deviceName => widget.name?.isNotEmpty == true ? widget.name! : 'Device';

  @override
  void initState() {
    super.initState();
    _fetchDeviceSettings();
    _loadCaneUser();
  }

  Future<void> _fetchDeviceSettings() async {
    try {
      final isLightMode = await _dbService.getDeviceLightMode(widget.id);
      if (mounted) setState(() => _lightMode = isLightMode);
    } catch (e) {
      if (mounted) await _alert('Error', 'Failed to fetch device settings.');
    }
  }

  Future<void> _handleLightModeChange(bool newValue) async {
    final previousValue = _lightMode;
    setState(() => _lightMode = newValue);
    try {
      await _dbService.updateDeviceLightMode(widget.id, newValue);
    } catch (e) {
      setState(() => _lightMode = previousValue);
      if (mounted) await _alert('Update Failed', 'Could not save Light Mode setting. Please check your connection.');
    }
  }

  Future<void> _handleUnpair() async {
    setState(() => _isUnpairing = true);
    try {
      await _dbService.unpairDevice(widget.id);
      if (mounted) {
        await _alert('Unpaired', 'The Smart Cane has been removed from your account.');
        if (mounted) Navigator.of(context).pushReplacementNamed('/');
      }
    } catch (e) {
      if (mounted) await _alert('Error', 'Failed to unpair the device.');
      setState(() => _isUnpairing = false);
    }
  }

  Future<void> _generateShareCode() async {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rand = Random.secure();
    final newCode = List.generate(6, (_) => chars[rand.nextInt(chars.length)]).join().toUpperCase();

    await _dbService.updateDeviceShareCode(widget.id, newCode);
    setState(() => _activeShareCode = newCode);
  }

  Future<void> _copyToClipboard() async {
    if (_activeShareCode != null) {
      await Clipboard.setData(ClipboardData(text: _activeShareCode!));
      if (mounted) await _alert('Copied!', 'Share code copied to clipboard. You can now paste it in a message.');
    }
  }

  Future<void> _loadCaneUser() async {
    try {
      final row = await _dbService.fetchCaneUser(widget.id);
      if (!mounted) return;
      if (row == null) {
        setState(() => _roleFailed = true);
        return;
      }
      final profile = row['cane_user'] as Map?;
      final name = (profile?['full_name'] as String?)?.trim() ?? '';
      setState(() {
        _hasUser = row['user_id'] != null;
        _isSolo = row['user_id'] != null && row['user_id'] == row['guardian_id'];
        _caneUserName = name.isNotEmpty ? name : 'Cane user';
        _roleLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _roleFailed = true);
    }
  }

  String _errText(Object e) {
    final raw = e is PostgrestException ? e.message : e.toString();
    return raw.replaceFirst('Exception: ', '');
  }

  Future<bool> _confirm(String title, String message, String confirmLabel,
      {bool destructive = false}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel,
                style: TextStyle(color: destructive ? _Colors.alert : _Colors.primary)),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _scanUser() async {
    if (_hasUser &&
        !await _confirm('Replace cane user?',
            '$_caneUserName will stop being the user of $_deviceName and the new person will take over.',
            'Continue')) {
      return;
    }
    if (!mounted) return;
    final result = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => ScanUserQrScreen(deviceId: widget.id)),
    );
    if (result == null || !mounted) return;
    await _loadCaneUser();
    if (mounted) {
      await _alert('User linked',
          '${result['user_name'] ?? 'The person'} is now the user of $_deviceName.');
    }
  }

  Future<void> _swapRoles() async {
    final ok = await _confirm(
      'Swap roles?',
      'You will become the cane user and $_caneUserName will become the guardian of $_deviceName. '
          'You will lose guardian controls for this cane.',
      'Swap',
    );
    if (!ok) return;
    setState(() => _roleBusy = true);
    try {
      await _dbService.swapGuardianUser(widget.id);
      if (!mounted) return;
      await _alert('Roles swapped',
          '$_caneUserName is now the guardian of $_deviceName and you are the cane user.');
      if (mounted) Navigator.of(context).pushReplacementNamed('/');
    } catch (e) {
      if (mounted) await _alert('Could not swap', _errText(e));
      if (mounted) setState(() => _roleBusy = false);
    }
  }

  Future<void> _unlinkUser() async {
    final ok = await _confirm(
      'Unlink user?',
      '$_caneUserName will no longer be the user of $_deviceName. Emergency calls will not work until a new user is linked.',
      'Unlink',
      destructive: true,
    );
    if (!ok) return;
    setState(() => _roleBusy = true);
    try {
      await _dbService.unlinkUser(widget.id);
      await _loadCaneUser();
    } catch (e) {
      if (mounted) await _alert('Could not unlink', _errText(e));
    }
    if (mounted) setState(() => _roleBusy = false);
  }

  Future<void> _alert(String title, String message) {
    return showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  void _openGeofenceEditor() =>
      Navigator.of(context).pushReplacementNamed('/geofence-editor', arguments: {
        'id': widget.id,
        'name': widget.name,
        'lat': widget.lat,
        'lng': widget.lng,
      });

  void _openRoutes() => Navigator.of(context).pushNamed('/routes', arguments: {
        'id': widget.id,
        'name': widget.name,
        'lat': widget.lat,
        'lng': widget.lng,
      });

  String get _caneUserLine => _hasUser ? 'Cane user: $_caneUserName' : 'No user linked';
  String get _caneUserDesc => _hasUser
      ? 'Carries this cane. Their phone shares the cane location.'
      : 'Ask the person who carries the cane to open Settings, Link me as a cane user, then scan their QR.';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _Colors.bg,
      body: SafeArea(
        child: Stack(
          children: [
            // While the unpair question is open, TalkBack must not reach the
            // page behind it.
            ExcludeSemantics(excluding: _isDeleteModalVisible, child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _Colors.border))),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _CircleIconButton(icon: Icons.arrow_back, onTap: () => Navigator.of(context).pop()),
                      A11yHeading(child: Text('$_deviceName Settings', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _Colors.textMain))),
                      const SizedBox(width: 40),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                    children: [
                      const _SectionTitle('Cane Status'),
                      _SectionCard(children: [
                        _InfoRow(
                          icon: Icons.person_outline,
                          label: 'Linked user',
                          value: _roleFailed
                              ? 'Unavailable'
                              : !_roleLoaded
                              ? 'Checking...'
                              : (!_hasUser ? 'None' : (_isSolo ? 'You (solo)' : _caneUserName)),
                        ),
                        const _RowDivider(),
                        _InfoRow(
                          icon: Icons.shield_outlined,
                          label: 'Mode',
                          value: _roleFailed
                              ? 'Unavailable'
                              : (!_roleLoaded ? 'Checking...' : (_isSolo ? 'Solo' : 'Guardian')),
                          description: (!_roleLoaded || _roleFailed)
                              ? null
                              : (_isSolo
                                  ? 'You are both guardian and cane user. SOS calls go to your emergency contacts.'
                                  : (_hasUser
                                      ? 'A guardian watches this cane and the linked user carries it.'
                                      : 'No one carries this cane yet, so SOS cannot start a call. Guardians still get a push.')),
                        ),
                      ]),

                      const _SectionTitle('Hardware Modules'),
                      _SectionCard(children: [
                        _SettingRow(icon: Icons.lightbulb_outline, label: 'Light Mode', description: 'On = better for dark places, Off = saves battery in well-lit areas', value: _lightMode, onChanged: _handleLightModeChange),
                      ]),

                      const _SectionTitle('Safety Zones'),
                      _SectionCard(children: [
                        _SettingRow(icon: Icons.map_outlined, label: 'Enable Geofencing', description: 'Track boundaries and restricted areas', value: _geofencing, onChanged: (v) => setState(() => _geofencing = v)),
                        const _RowDivider(),
                        A11yButton(
                          label: 'Manage Geofences. Draw safe boundaries and danger zones',
                          hint: _geofencing ? 'Opens the geofence editor' : 'Turn on Enable Geofencing first',
                          enabled: _geofencing,
                          onTap: _openGeofenceEditor,
                          child: InkWell(
                          onTap: !_geofencing ? null : _openGeofenceEditor,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 15),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      margin: const EdgeInsets.only(right: 15),
                                      decoration: BoxDecoration(color: _geofencing ? const Color(0xFFE0F2FE) : const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
                                      child: Icon(Icons.map_outlined, size: 20, color: _geofencing ? _Colors.primary : _Colors.textSub),
                                    ),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Manage Geofences', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _geofencing ? _Colors.textMain : _Colors.textSub)),
                                        const SizedBox(height: 2),
                                        const Text('Draw safe boundaries and danger zones', style: TextStyle(fontSize: 14, color: _Colors.textSub)),
                                      ],
                                    ),
                                  ],
                                ),
                                Icon(Icons.chevron_right, size: 20, color: _geofencing ? _Colors.border : Colors.transparent),
                              ],
                            ),
                          ),
                        ),
                        ),
                      ]),

                      const _SectionTitle('Walking Routes'),
                      _SectionCard(children: [
                        A11yButton(
                          label: 'Manage Routes. Saved walks with turn-by-turn steps',
                          hint: 'Opens the routes for this cane',
                          onTap: _openRoutes,
                          child: InkWell(
                          onTap: _openRoutes,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 15, horizontal: 15),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    SizedBox(
                                      width: 36,
                                      height: 36,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(color: Color(0xFFE0F2FE), borderRadius: BorderRadius.all(Radius.circular(10))),
                                        child: Icon(Icons.route, size: 20, color: _Colors.primary),
                                      ),
                                    ),
                                    SizedBox(width: 15),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Manage Routes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _Colors.textMain)),
                                        SizedBox(height: 2),
                                        Text('Saved walks with turn-by-turn steps', style: TextStyle(fontSize: 14, color: _Colors.textSub)),
                                      ],
                                    ),
                                  ],
                                ),
                                Icon(Icons.chevron_right, size: 20, color: _Colors.border),
                              ],
                            ),
                          ),
                        ),
                        ),
                      ]),

                      if (_isSolo) ...[
                        const _SectionTitle('Cane User'),
                        _SectionCard(children: [
                          const Padding(
                            padding: EdgeInsets.all(15),
                            child: Row(
                              children: [
                                Icon(Icons.person_outline, size: 24, color: _Colors.textSub),
                                SizedBox(width: 15),
                                Expanded(
                                  child: Text(
                                    'You use this cane yourself. Emergency contacts are managed in Settings > Emergency contacts.',
                                    style: TextStyle(fontSize: 14, color: _Colors.textSub, height: 1.4),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ]),
                      ] else ...[
                      const _SectionTitle('Cane User'),
                      _SectionCard(children: [
                        SpeakGroup(
                          label: Spoken.join([_caneUserLine, _caneUserDesc]),
                          child: Padding(
                          padding: const EdgeInsets.all(15),
                          child: Row(
                            children: [
                              const Icon(Icons.person_outline, size: 24, color: _Colors.textSub),
                              const SizedBox(width: 15),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_hasUser ? _caneUserName : 'No user linked',
                                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _Colors.textMain)),
                                    const SizedBox(height: 2),
                                    Text(
                                        _hasUser
                                            ? 'Carries this cane. Their phone shares the cane location.'
                                            : 'Ask the person who carries the cane to open Settings > Link me as a cane user, then scan their QR.',
                                        style: const TextStyle(fontSize: 14, color: _Colors.textSub, height: 1.4)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        ),
                        const _RowDivider(),
                        _ActionRow(
                          icon: Icons.qr_code_scanner,
                          label: _hasUser ? 'Scan QR to replace user' : 'Scan QR to link user',
                          enabled: !_roleBusy,
                          onTap: _scanUser,
                        ),
                        if (_hasUser) ...[
                          const _RowDivider(),
                          _ActionRow(
                            icon: Icons.swap_horiz,
                            label: 'Swap roles with $_caneUserName',
                            enabled: !_roleBusy,
                            onTap: _swapRoles,
                          ),
                          const _RowDivider(),
                          _ActionRow(
                            icon: Icons.person_remove_outlined,
                            label: 'Unlink user',
                            destructive: true,
                            enabled: !_roleBusy,
                            onTap: _unlinkUser,
                          ),
                        ],
                      ]),
                      ],

                      // Caregiver access
                      Container(
                        padding: const EdgeInsets.all(20),
                        margin: const EdgeInsets.only(bottom: 20),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(15), border: Border.all(color: _Colors.border)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _SectionTitle('Caregiver Access'),
                            const Text('Generate a temporary code to allow a family member or caregiver to view this device.',
                                style: TextStyle(fontSize: 14, color: _Colors.textSub, height: 1.4)),
                            const SizedBox(height: 15),
                            if (_activeShareCode != null)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: _Colors.bg,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: _Colors.primary, style: BorderStyle.solid),
                                ),
                                child: Column(
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text('Share this code:', style: TextStyle(fontSize: 14, color: _Colors.textSub)),
                                        TextButton.icon(
                                          onPressed: _generateShareCode,
                                          icon: const Icon(Icons.refresh_outlined, size: 16, color: _Colors.primary),
                                          label: const Text('Refresh', style: TextStyle(color: _Colors.primary, fontSize: 14, fontWeight: FontWeight.bold)),
                                          style: TextButton.styleFrom(backgroundColor: const Color(0xFFE0F2FE), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6)),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    A11yButton(
                                      label: 'Share code: ${Spoken.spelled(_activeShareCode!)}',
                                      hint: 'Double tap to copy the code',
                                      onTap: _copyToClipboard,
                                      child: InkWell(
                                      onTap: _copyToClipboard,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 15),
                                        margin: const EdgeInsets.symmetric(vertical: 10),
                                        decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(10)),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Text(_activeShareCode!, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: _Colors.primary, letterSpacing: 5)),
                                            Container(
                                              margin: const EdgeInsets.only(left: 15),
                                              padding: const EdgeInsets.all(8),
                                              decoration: BoxDecoration(color: const Color(0xFFDBEAFE), borderRadius: BorderRadius.circular(8)),
                                              child: const Icon(Icons.copy_outlined, size: 20, color: _Colors.primary),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    ),
                                    const Text('This code will expire once used.', style: TextStyle(fontSize: 14, color: _Colors.alert)),
                                  ],
                                ),
                              )
                            else
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  onPressed: _generateShareCode,
                                  icon: const Icon(Icons.vpn_key_outlined, size: 20, color: Colors.white),
                                  label: const Text('Generate Share Code', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                                  style: ElevatedButton.styleFrom(backgroundColor: _Colors.primary, padding: const EdgeInsets.all(15), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                                ),
                              ),
                          ],
                        ),
                      ),

                      A11yButton(
                        label: 'Unpair $_deviceName',
                        hint: 'Asks you to confirm first',
                        onTap: () => setState(() => _isDeleteModalVisible = true),
                        child: InkWell(
                        onTap: () => setState(() => _isDeleteModalVisible = true),
                        borderRadius: BorderRadius.circular(15),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFFFECACA))),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.delete_outline, size: 20, color: _Colors.alert),
                              const SizedBox(width: 8),
                              Text('Unpair $_deviceName', style: const TextStyle(color: _Colors.alert, fontSize: 16, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                      ),
                    ],
                  ),
                ),
              ],
            )),
            if (_isDeleteModalVisible)
              _RemoveDeviceModal(
                isUnpairing: _isUnpairing,
                onCancel: () => setState(() => _isDeleteModalVisible = false),
                onConfirm: _handleUnpair,
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle(this.title);
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 5),
      child: A11yHeading(
        child: Text(title.toUpperCase(),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _Colors.textSub, letterSpacing: 0.5)),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final List<Widget> children;
  const _SectionCard({required this.children});
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 25),
      decoration: BoxDecoration(color: _Colors.card, borderRadius: BorderRadius.circular(15), border: Border.all(color: _Colors.border)),
      child: Column(children: children),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(left: 65),
        child: Divider(height: 1, color: _Colors.border),
      );
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String? description;

  const _InfoRow({required this.icon, required this.label, required this.value, this.description});

  @override
  Widget build(BuildContext context) {
    return SpeakGroup(
      label: Spoken.join(['$label: $value', description]),
      child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            margin: const EdgeInsets.only(right: 15),
            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 20, color: _Colors.textSub),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _Colors.textMain)),
                    Flexible(
                      child: Text(value,
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _Colors.primary)),
                    ),
                  ],
                ),
                if (description != null) ...[
                  const SizedBox(height: 2),
                  Text(description!, style: const TextStyle(fontSize: 14, color: _Colors.textSub, height: 1.4)),
                ],
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? description;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingRow({required this.icon, required this.label, this.description, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    // The text and its Switch are ONE stop, announced as a switch with its
    // state ("Light Mode, switch, on"); double tap flips it.
    return SpeakGroup(
      label: Spoken.join([label, description]),
      toggled: value,
      onTap: () => onChanged(!value),
      child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 15),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  margin: const EdgeInsets.only(right: 15),
                  decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, size: 20, color: _Colors.textSub),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _Colors.textMain)),
                      if (description != null) ...[
                        const SizedBox(height: 2),
                        Text(description!, style: const TextStyle(fontSize: 14, color: _Colors.textSub)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged, activeColor: Colors.white, activeTrackColor: _Colors.success, inactiveTrackColor: const Color(0xFFCBD5E1)),
        ],
      ),
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String label;
  const _CircleIconButton({required this.icon, required this.onTap, this.label = 'Back'});
  @override
  Widget build(BuildContext context) {
    return SpeakButton(
      label: label,
      onTap: onTap,
      child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: _Colors.card, shape: BoxShape.circle, border: Border.all(color: _Colors.border)),
        child: Icon(icon, size: 24, color: _Colors.textMain),
      ),
      ),
    );
  }
}

class _RemoveDeviceModal extends StatelessWidget {
  final bool isUnpairing;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  const _RemoveDeviceModal({required this.isUnpairing, required this.onCancel, required this.onConfirm});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Remove device?',
      child: Container(
      color: const Color(0x990F172A),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(20),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 340),
        padding: const EdgeInsets.all(25),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 20)]),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              margin: const EdgeInsets.only(bottom: 15),
              decoration: const BoxDecoration(color: Color(0xFFFEF2F2), shape: BoxShape.circle),
              child: const Icon(Icons.warning_amber_rounded, size: 32, color: _Colors.alert),
            ),
            const Text('Remove Device?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: _Colors.textMain)),
            const SizedBox(height: 10),
            const Text(
              'Are you sure you want to unpair this SmartCaneApp cane? It will be removed from your dashboard and tracking will stop.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: _Colors.textSub, height: 1.4),
            ),
            const SizedBox(height: 25),
            Row(
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 50),
                    child: ElevatedButton(
                      onPressed: onCancel,
                      style: ElevatedButton.styleFrom(backgroundColor: _Colors.alert, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                      child: const Text('Cancel', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 50),
                    child: ElevatedButton(
                      onPressed: isUnpairing ? null : onConfirm,
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF1F5F9), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                      child: const Text('Remove', style: TextStyle(color: Color(0xFF475569), fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ));
  }
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;
  final bool enabled;

  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final color = destructive ? _Colors.alert : _Colors.primary;
    return A11yButton(
      label: label,
      enabled: enabled,
      onTap: onTap,
      child: InkWell(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 15),
          child: Row(
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(width: 15),
              Expanded(
                child: Text(label,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color)),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}