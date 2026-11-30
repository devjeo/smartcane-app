import 'package:flutter/material.dart';
import '../../services/speech_service.dart';
import '../../theme/app_colors.dart';

/// "Voice guidance" card on My Cane: speed and volume of the spoken walking
/// directions, SOS and call messages, with a button to hear them.
///
/// The settings are saved in SharedPreferences. The background service reads
/// them every time it speaks (see SpeechService), so a change applies to the
/// very next instruction, even in the middle of a walk.
class VoiceSettingsCard extends StatefulWidget {
  const VoiceSettingsCard({super.key});

  @override
  State<VoiceSettingsCard> createState() => _VoiceSettingsCardState();
}

class _VoiceSettingsCardState extends State<VoiceSettingsCard> {
  double _rate = SpeechService.defaultRate;
  double _volume = SpeechService.defaultVolume;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await SpeechService.loadRate();
      final v = await SpeechService.loadVolume();
      if (!mounted) return;
      setState(() {
        _rate = r;
        _volume = v;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _test() async {
    // Make sure the latest slider values are saved before speaking.
    await SpeechService.saveRate(_rate);
    await SpeechService.saveVolume(_volume);
    await SpeechService.instance.speak('This is how your walking directions will sound. '
        'In 50 metres, turn left.');
  }

  String _speedWords(double v) {
    final pct = (v / SpeechService.defaultRate * 100).round();
    return '$pct percent of normal speed';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const ExcludeSemantics(
                  child: Icon(Icons.record_voice_over, size: 28, color: AppColors.primary)),
              const SizedBox(width: 12),
              Semantics(
                header: true,
                child: const Text('Voice guidance',
                    style: TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Speed: ${(_rate / SpeechService.defaultRate * 100).round()}%',
              style: const TextStyle(fontSize: 15, color: AppColors.textMain)),
          Slider(
            value: _rate,
            min: SpeechService.minRate,
            max: SpeechService.maxRate,
            divisions: 10,
            label: '${(_rate / SpeechService.defaultRate * 100).round()}%',
            semanticFormatterCallback: _speedWords,
            onChanged: _loaded ? (v) => setState(() => _rate = v) : null,
            onChangeEnd: (v) => SpeechService.saveRate(v),
          ),
          const SizedBox(height: 4),
          Text('Volume: ${(_volume * 100).round()}%',
              style: const TextStyle(fontSize: 15, color: AppColors.textMain)),
          Slider(
            value: _volume,
            min: 0.2,
            max: 1.0,
            divisions: 8,
            label: '${(_volume * 100).round()}%',
            semanticFormatterCallback: (v) => '${(v * 100).round()} percent',
            onChanged: _loaded ? (v) => setState(() => _volume = v) : null,
            onChangeEnd: (v) => SpeechService.saveVolume(v),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56, minWidth: double.infinity),
            child: OutlinedButton.icon(
              onPressed: _loaded ? _test : null,
              icon: const Icon(Icons.volume_up),
              label: const Text('Test voice', style: TextStyle(fontSize: 16)),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
