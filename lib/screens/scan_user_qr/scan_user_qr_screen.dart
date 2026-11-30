import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/supabase_service.dart';
import '../link_as_user/link_as_user_screen.dart';

/// Guardian side: scans the QR shown on the future user's phone
/// (Settings -> Link me as a cane user) and links that person to [deviceId].
/// Pops with the `claim_user_link` result map on success.
class ScanUserQrScreen extends StatefulWidget {
  final String deviceId;
  const ScanUserQrScreen({super.key, required this.deviceId});

  @override
  State<ScanUserQrScreen> createState() => _ScanUserQrScreenState();
}

class _ScanUserQrScreenState extends State<ScanUserQrScreen> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 1500,
  );

  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _friendly(Object e) {
    final raw = e is PostgrestException ? e.message : e.toString();
    if (raw.contains('invalid, used or expired')) {
      return 'That code is expired or was already used. Ask for a new one.';
    }
    if (raw.contains('own cane')) {
      return 'You cannot link yourself. The cane user must scan with their own account.';
    }
    if (raw.contains('not allowed')) {
      return 'Only this cane\'s guardian can link a user.';
    }
    return raw.replaceFirst('Exception: ', '');
  }

  bool _torchOn = false;

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {
      if (mounted) setState(() => _message = 'This phone has no flashlight the camera can use.');
    }
  }

  /// Typing the code is the way in for a guardian who cannot aim a camera.
  /// Accepts the bare code, the code with spaces or dashes (as the user's
  /// phone shows it), or the whole "smartcane-user:..." text.
  Future<void> _typeCode() async {
    final entered = await showDialog<String>(
      context: context,
      builder: (_) => const _CodeDialog(),
    );
    if (entered == null) return;
    var t = entered.replaceAll(RegExp(r'[\s-]'), '');
    if (t.startsWith(LinkAsUserScreen.qrPrefix)) t = t.substring(LinkAsUserScreen.qrPrefix.length);
    if (t.isEmpty) {
      setState(() => _message = 'No code was typed.');
      return;
    }
    await _link(t);
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;

    String? token;
    for (final b in capture.barcodes) {
      final v = b.rawValue;
      if (v != null && v.startsWith(LinkAsUserScreen.qrPrefix)) {
        token = v.substring(LinkAsUserScreen.qrPrefix.length);
        break;
      }
    }
    if (token == null || token.isEmpty) {
      if (capture.barcodes.isNotEmpty && mounted) {
        setState(() => _message = 'That is not a SmartCane user code.');
      }
      return;
    }

    await _link(token);
  }

  Future<void> _link(String token) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await SupabaseService.instance.claimUserLink(widget.deviceId, token);
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = _friendly(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan the user\'s QR'),
        actions: [
          IconButton(
            tooltip: _torchOn ? 'Turn flashlight off' : 'Turn flashlight on',
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            onPressed: _toggleTorch,
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'Camera permission is needed to scan the code. Allow it in the app settings.'
                      : 'Could not start the camera.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
            ),
          ),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 40,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
            // Live region: "Linking...", errors and hints are read as they appear.
            Semantics(
              liveRegion: true,
              container: true,
              child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: _busy
                  ? const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                        SizedBox(width: 12),
                        Text('Linking...', style: TextStyle(color: Colors.white)),
                      ],
                    )
                  : Text(
                      _message ??
                          'Point the camera at the QR on the cane user\'s phone\n(Settings > Link me as a cane user).',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: _message != null ? const Color(0xFFFCA5A5) : Colors.white,
                          fontSize: 14,
                          height: 1.4),
                    ),
            ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52, minWidth: double.infinity),
              child: FilledButton.icon(
                onPressed: _busy ? null : _typeCode,
                icon: const Icon(Icons.keyboard),
                label: const Text('Type the code instead', style: TextStyle(fontSize: 16)),
              ),
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for the code shown on the cane user's phone.
class _CodeDialog extends StatefulWidget {
  const _CodeDialog();

  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Type the code'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Type or paste the code shown under the QR on the cane user\'s phone. '
              'Spaces and dashes are ignored.'),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (v) => Navigator.of(context).pop(v),
            decoration: const InputDecoration(
              labelText: 'Link code',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.of(context).pop(_c.text), child: const Text('Link')),
      ],
    );
  }
}
