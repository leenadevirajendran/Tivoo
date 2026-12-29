import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/luxe_theme.dart';
import '../../data/music_api.dart';
import '../../domain/models/music_track.dart';

/// Called with the chosen song (null = no music) and the two volumes (0..1).
typedef MusicApplyCallback = void Function(MusicTrack? track, double originalVol, double musicVol);

/// Loads songs for [MusicPickerSheet]. Tests swap it for a fake.
typedef MusicLoader = Future<MusicList> Function({String? query, String? mood});

/// Free songs (Kevin MacLeod, CC BY 4.0) from the server: search, moods, a short
/// preview, and the credit line the licence asks for.
class MusicPickerSheet extends StatefulWidget {
  const MusicPickerSheet({
    super.key,
    this.initialTrack,
    this.initialOriginalVolume = 1.0,
    this.initialMusicVolume = 0.7,
    this.showVolumes = true,
    this.loader,
    required this.onApply,
  });

  final MusicTrack? initialTrack;
  final double initialOriginalVolume;
  final double initialMusicVolume;
  final bool showVolumes;
  final MusicLoader? loader;
  final MusicApplyCallback onApply;

  static Future<void> show(
    BuildContext context, {
    MusicTrack? initialTrack,
    double initialOriginalVolume = 1.0,
    double initialMusicVolume = 0.7,
    bool showVolumes = true,
    required MusicApplyCallback onApply,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MusicPickerSheet(
        initialTrack: initialTrack,
        initialOriginalVolume: initialOriginalVolume,
        initialMusicVolume: initialMusicVolume,
        showVolumes: showVolumes,
        onApply: onApply,
      ),
    );
  }

  @override
  State<MusicPickerSheet> createState() => _MusicPickerSheetState();
}

class _MusicPickerSheetState extends State<MusicPickerSheet> {
  static const _previewLength = Duration(seconds: 15);

  late MusicTrack? _selected = widget.initialTrack;
  late double _origVol = widget.initialOriginalVolume;
  late double _musicVol = widget.initialMusicVolume;

  final _searchCtl = TextEditingController();
  Timer? _searchDebounce;
  String? _mood;
  List<String> _moods = const [];
  List<MusicTrack> _tracks = const [];
  bool _loading = true;
  String? _error;
  int _loadSeq = 0;

  AudioPlayer? _player;
  String? _previewingId;
  Timer? _previewStop;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _previewStop?.cancel();
    _player?.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final loader = widget.loader ?? MusicApi.list;
      final list = await loader(query: _searchCtl.text, mood: _mood);
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _tracks = list.items;
        if (_moods.isEmpty || _mood == null && _searchCtl.text.trim().isEmpty) _moods = list.moods;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e is MusicApiException ? e.message : 'Could not load songs. Please try again.';
        _loading = false;
      });
    }
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), _load);
  }

  void _pickMood(String? mood) {
    if (_mood == mood) return;
    setState(() => _mood = mood);
    _load();
  }

  Future<void> _togglePreview(MusicTrack t) async {
    _previewStop?.cancel();
    final player = _player ??= AudioPlayer();
    if (_previewingId == t.id) {
      await player.stop();
      if (mounted) setState(() => _previewingId = null);
      return;
    }
    setState(() => _previewingId = t.id);
    try {
      await player.stop();
      await player.setVolume(_musicVol.clamp(0.2, 1.0));
      await player.play(UrlSource(t.url));
      _previewStop = Timer(_previewLength, () {
        player.stop();
        if (mounted) setState(() => _previewingId = null);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _previewingId = null);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not play this song. Please try again.')),
      );
    }
  }

  void _done() {
    _player?.stop();
    widget.onApply(_selected, _origVol, _musicVol);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);

    return Container(
      constraints: BoxConstraints(maxHeight: mq.size.height * 0.85),
      padding: EdgeInsets.fromLTRB(18, 14, 18, 16 + mq.padding.bottom + mq.viewInsets.bottom),
      decoration: const BoxDecoration(
        color: Color(0xFF131526),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: Color(0x3300E5FF), width: 1.2)),
        boxShadow: [BoxShadow(color: Colors.black87, blurRadius: 28, offset: Offset(0, -6))],
      ),
      child: SafeArea(
        top: false,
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
            Row(
              children: [
                const Icon(Icons.music_note_rounded, color: LuxeColors.gold, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Add Music',
                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                if (_selected != null)
                  TextButton(
                    key: const ValueKey('music_remove'),
                    onPressed: () => setState(() => _selected = null),
                    child: const Text('Remove', style: TextStyle(color: Colors.white60)),
                  ),
                TextButton(
                  key: const ValueKey('music_done'),
                  onPressed: _done,
                  child: const Text('Done', style: TextStyle(color: LuxeColors.gold, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            if (_selected != null) _selectedRow(_selected!),
            if (widget.showVolumes) ...[
              const SizedBox(height: 8),
              _volumes(context),
            ],
            const SizedBox(height: 10),
            _searchField(),
            const SizedBox(height: 8),
            _moodChips(),
            const SizedBox(height: 8),
            Flexible(child: _list()),
            const SizedBox(height: 6),
            const Text(
              'Free music by Kevin MacLeod (incompetech.com), licensed under CC BY 4.0.',
              style: TextStyle(color: Colors.white38, fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }

  Widget _selectedRow(MusicTrack t) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Color(0xFF4CD964), size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Using: ${t.displayTitle}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ],
        ),
      );

  Widget _volumes(BuildContext context) {
    Widget slider(String label, IconData icon, double value, Color color, ValueChanged<double> onChanged) {
      return Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          SizedBox(width: 92, child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 12))),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(activeTrackColor: color, thumbColor: color, trackHeight: 3),
              child: Slider(value: value, onChanged: onChanged),
            ),
          ),
          SizedBox(
            width: 36,
            child: Text('${(value * 100).round()}%', style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0x661E1A3C),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: Column(
        children: [
          slider('Video sound', Icons.mic_none_rounded, _origVol, const Color(0xFF9D4EDD),
              (v) => setState(() => _origVol = v)),
          slider('Music', Icons.music_note_rounded, _musicVol, LuxeColors.gold, (v) {
            setState(() => _musicVol = v);
            _player?.setVolume(v.clamp(0.2, 1.0));
          }),
        ],
      ),
    );
  }

  Widget _searchField() => TextField(
        key: const ValueKey('music_search'),
        controller: _searchCtl,
        onChanged: _onSearchChanged,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search songs',
          hintStyle: const TextStyle(color: Colors.white38),
          prefixIcon: const Icon(Icons.search_rounded, color: Colors.white54, size: 20),
          filled: true,
          fillColor: const Color(0x441E1A3C),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        ),
      );

  Widget _moodChips() {
    final moods = <String?>[null, ..._moods];
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: moods.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final m = moods[i];
          final on = _mood == m;
          return ChoiceChip(
            label: Text(m ?? 'All'),
            selected: on,
            onSelected: (_) => _pickMood(m),
            labelStyle: TextStyle(color: on ? Colors.black : Colors.white70, fontSize: 12, fontWeight: FontWeight.w700),
            selectedColor: LuxeColors.gold,
            backgroundColor: const Color(0x441E1A3C),
            side: BorderSide(color: on ? LuxeColors.gold : Colors.white12),
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
          );
        },
      ),
    );
  }

  Widget _list() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(color: LuxeColors.gold, strokeWidth: 2)),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            TextButton(onPressed: _load, child: const Text('Try again', style: TextStyle(color: LuxeColors.gold))),
          ],
        ),
      );
    }
    if (_tracks.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('No songs found', style: TextStyle(color: Colors.white54))),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      physics: const BouncingScrollPhysics(),
      itemCount: _tracks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (_, i) => _trackRow(_tracks[i]),
    );
  }

  Widget _trackRow(MusicTrack t) {
    final isSelected = _selected?.id == t.id;
    final isPlaying = _previewingId == t.id;
    return Container(
      key: ValueKey('music_track_${t.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0x339D4EDD) : const Color(0x441E1A3C),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isSelected ? const Color(0xFFFF2A85) : Colors.white10, width: isSelected ? 1.4 : 1),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _togglePreview(t),
            child: Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [Color(0xFF9D4EDD), Color(0xFFFF2A85)]),
              ),
              child: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 20),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '${t.artist} • ${t.mood} • ${t.durationLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => setState(() => _selected = t),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: isSelected
                    ? const LinearGradient(colors: [Color(0xFF4CD964), Color(0xFF2E7D32)])
                    : const LinearGradient(colors: [Color(0xFF00E5FF), Color(0xFF2979FF)]),
              ),
              child: Text(
                isSelected ? 'Selected ✓' : 'Use',
                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
