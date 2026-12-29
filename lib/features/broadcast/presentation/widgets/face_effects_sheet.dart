import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/services/face_effects.dart';
import '../../../../core/theme/luxe_theme.dart';

/// The host's Effects panel: a Beauty slider and face stickers. Changes apply at once, so
/// the host sees them on the camera while choosing.
class FaceEffectsSheet extends StatefulWidget {
  const FaceEffectsSheet({super.key, required this.initial, required this.onChanged});

  final FaceEffect initial;
  final ValueChanged<FaceEffect> onChanged;

  static Future<void> show(
    BuildContext context, {
    required FaceEffect initial,
    required ValueChanged<FaceEffect> onChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      // Keep the camera visible above the panel.
      barrierColor: Colors.black12,
      builder: (_) => FaceEffectsSheet(initial: initial, onChanged: onChanged),
    );
  }

  @override
  State<FaceEffectsSheet> createState() => _FaceEffectsSheetState();
}

class _FaceEffectsSheetState extends State<FaceEffectsSheet> {
  late FaceEffect _effect = widget.initial;
  String? _status;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refreshStatus());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    final line = await FaceEffects.statusLine();
    if (mounted && line != _status) setState(() => _status = line);
  }

  void _update(FaceEffect next) {
    setState(() => _effect = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final width = MediaQuery.sizeOf(context).width;
    final tile = (width * 0.15).clamp(50.0, 64.0);
    return Container(
      padding: EdgeInsets.fromLTRB(0, 10, 0, bottom > 0 ? bottom + 8 : 16),
      decoration: BoxDecoration(
        color: const Color(0xF20F0B2A),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                const Text(
                  'Effects',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                if (_effect.sticker != FaceSticker.none || _effect.beauty > 0.01)
                  TextButton(
                    // The colour filter has its own row on the camera screen, so keep it.
                    onPressed: () => _update(_effect.copyWith(sticker: FaceSticker.none, beauty: 0)),
                    child: const Text('Reset', style: TextStyle(color: LuxeColors.gold)),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
            child: Row(
              children: [
                const Icon(Icons.face_retouching_natural_rounded, color: Colors.white70, size: 22),
                const SizedBox(width: 8),
                const Text('Beauty', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: LuxeColors.gold,
                      thumbColor: LuxeColors.gold,
                      inactiveTrackColor: Colors.white24,
                      overlayColor: LuxeColors.gold.withValues(alpha: 0.15),
                    ),
                    child: Slider(
                      value: _effect.beauty,
                      onChanged: (v) => _update(_effect.copyWith(beauty: v)),
                    ),
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: Text(
                    '${(_effect.beauty * 100).round()}%',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 6, 20, 10),
            child: Text(
              'Face stickers',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ),
          SizedBox(
            height: tile + 26,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: FaceSticker.values.length,
              separatorBuilder: (context, index) => const SizedBox(width: 12),
              itemBuilder: (context, i) {
                final sticker = FaceSticker.values[i];
                final selected = sticker == _effect.sticker;
                return Semantics(
                  button: true,
                  selected: selected,
                  label: '${sticker.label} sticker',
                  child: GestureDetector(
                    onTap: () => _update(_effect.copyWith(sticker: sticker)),
                    child: Column(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: tile,
                          height: tile,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.08),
                            border: Border.all(
                              color: selected ? LuxeColors.gold : Colors.white24,
                              width: selected ? 2.5 : 1,
                            ),
                          ),
                          child: Text(sticker.emoji, style: TextStyle(fontSize: tile * 0.45)),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          sticker.label,
                          style: TextStyle(
                            color: selected ? LuxeColors.gold : Colors.white70,
                            fontSize: 11,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (_status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(
                _status!,
                style: const TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }
}
