import 'package:flutter/material.dart';
import '../../a11y/semantics_helpers.dart';
import 'package:ionicons_plus/ionicons_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/background_location_service.dart'
    show stopBackgroundTracking;
import '../../services/main_tab_controller.dart';
import '../../services/supabase_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

/// Equivalent of `export default function SettingsTab()` in settings.tsx.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _profileName = 'Loading...';
  String _profileEmail = '';
  String _profileLocation = '...';
  String _initials = '';


  @override
  void initState() {
    super.initState();
    _loadUserProfile();
  }

  // Equivalent of the loadUserProfile() effect in settings.tsx
  Future<void> _loadUserProfile() async {
    try {
      final profile = await SupabaseService.instance.fetchProfile();
      if (profile == null || !mounted) return;

      final name = profile['full_name'] as String;
      final nameParts = name.split(' ').where((p) => p.isNotEmpty).toList();

      setState(() {
        _profileEmail = profile['email'] as String;
        _profileName = name;
        _profileLocation = profile['location'] as String;
        _initials = nameParts.length >= 2
            ? (nameParts.first[0] + nameParts.last[0]).toUpperCase()
            : name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase();
      });
    } catch (e) {
      debugPrint('Error loading profile: $e');
    }
  }

  // Equivalent of handleLogout()
  Future<void> _handleLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log Out'),
        content: const Text('Are you sure you want to log out of your Guardian account?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Log Out', style: TextStyle(color: AppColors.alert)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      // Stop the tracking service first: it holds its own copy of the session.
      await stopBackgroundTracking();
      await SupabaseService.instance.signOut();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('@user_token');
    } catch (e) {
      debugPrint('Logout Exception: $e');
    } finally {
      if (mounted) Navigator.of(context).pushReplacementNamed('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          children: [
            A11yHeading(
              child: const Text('Account Settings',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: AppColors.textMain)),
            ),
            const SizedBox(height: 25),

            // Profile card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(color: Color(0x0D000000), blurRadius: 10, offset: Offset(0, 4)),
                ],
              ),
              child: Row(
                children: [
                  // ONE stop for who is signed in; the edit button stays separate.
                  Expanded(
                    child: SpeakGroup(
                      label: Spoken.join([
                        'Your profile',
                        _profileName,
                        _profileEmail,
                        'Location: $_profileLocation',
                      ]),
                      child: Row(
                  children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: const BoxDecoration(color: Color(0xFFE0F2FE), shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Text(_initials,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.primary)),
                  ),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_profileName,
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                        Text(_profileEmail,
                            style: const TextStyle(fontSize: 14, color: AppColors.textSub)),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Ionicons.location, size: 12, color: AppColors.textSub),
                            const SizedBox(width: 4),
                            Text(_profileLocation,
                                style: const TextStyle(fontSize: 14, color: AppColors.textSub)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  ],
                      ),
                    ),
                  ),
                  Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(color: Color(0xFFF1F5F9), shape: BoxShape.circle),
                    child: IconButton(
                      tooltip: 'Edit profile',
                      padding: EdgeInsets.zero,
                      icon: const Icon(Ionicons.pencil, size: 18, color: AppColors.primary),
                      onPressed: () => Navigator.of(context).pushReplacementNamed('/edit-profile'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 30),

            _SectionTitle('Cane User'),
            _SectionCard(children: [
              _LinkRow(
                icon: Ionicons.people,
                label: 'Link me as a cane user',
                onTap: () async {
                  await Navigator.of(context).pushNamed('/link-as-user');
                  MainTabController.rolesChanged.value++;
                },
              ),
            ]),
            const SizedBox(height: 25),

            _SectionTitle('Emergency'),
            _SectionCard(children: [
              _LinkRow(
                icon: Icons.contact_phone_outlined,
                label: 'Emergency contacts',
                onTap: () => Navigator.of(context).pushNamed('/emergency-contacts'),
              ),
            ]),
            const SizedBox(height: 25),

            _SectionTitle('Display'),
            _SectionCard(children: [
              ValueListenableBuilder<bool>(
                valueListenable: DisplaySettings.highContrast,
                builder: (context, on, _) => SwitchListTile(
                  value: on,
                  onChanged: DisplaySettings.setHighContrast,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 4),
                  title: const Text('High contrast',
                      style: TextStyle(fontSize: 16, color: AppColors.textMain, fontWeight: FontWeight.w500)),
                  subtitle: const Text('Bolder text and stronger outlines. Also follows your phone\'s setting.',
                      style: TextStyle(fontSize: 14, color: AppColors.textSub)),
                ),
              ),
            ]),
            const SizedBox(height: 25),

            _SectionTitle('Support'),
            _SectionCard(children: [
              _LinkRow(
                icon: Ionicons.information_circle_outline,
                label: 'About SmartCaneApp',
                onTap: () => Navigator.of(context).pushReplacementNamed('/about'),
              ),
            ]),
            const SizedBox(height: 10),

            // Logout button
            A11yButton(
              label: 'Log out',
              hint: 'Asks you to confirm first',
              onTap: _handleLogout,
              child: InkWell(
              borderRadius: BorderRadius.circular(15),
              onTap: _handleLogout,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 16),
                margin: const EdgeInsets.only(top: 10, bottom: 20),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Ionicons.log_out_outline, size: 22, color: AppColors.alert),
                    SizedBox(width: 8),
                    Text('Log Out',
                        style: TextStyle(color: AppColors.alert, fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
            ),

            const Center(
              child: Text('SmartCaneApp v1.0.0',
                  style: TextStyle(color: AppColors.textSub, fontSize: 14)),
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
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
              fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textSub, letterSpacing: 0.5),
        ),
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
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(children: children),
    );
  }
}

/// Equivalent of `<SettingRow type="link" .../>`
class _LinkRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _LinkRow({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return A11yButton(
      label: label,
      onTap: onTap,
      child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 15),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 20, color: AppColors.textSub),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Text(label,
                      style: const TextStyle(fontSize: 16, color: AppColors.textMain, fontWeight: FontWeight.w500)),
                ),
              ],
            ),
            ),
            const Icon(Ionicons.chevron_forward, size: 20, color: AppColors.border),
          ],
        ),
      ),
      ),
    );
  }
}
