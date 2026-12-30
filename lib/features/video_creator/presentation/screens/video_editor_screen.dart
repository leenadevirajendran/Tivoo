import 'dart:async';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/constants/app_assets.dart';
import '../../../../core/theme/luxe_theme.dart';
import '../../../../core/utils/video_source.dart';
import '../../data/music_cache.dart';
import '../../domain/models/video_creation_state.dart';
import '../widgets/camera_effects_overlay.dart';
import '../widgets/editor_trim_timeline.dart';
import '../widgets/effects_bottom_sheet.dart';
import '../widgets/music_picker_sheet.dart';
import '../widgets/video_filters.dart';
import '../widgets/video_filter_overlay.dart';
import 'post_video_screen.dart';

class VideoEditorScreen extends StatefulWidget {
  final VideoCreationState creationState;

  const VideoEditorScreen({super.key, required this.creationState});

  @override
  State<VideoEditorScreen> createState() => _VideoEditorScreenState();
}

class _VideoEditorScreenState extends State<VideoEditorScreen> {
  late final VideoCreationState _state;
  VideoPlayerController? _controller;
  bool _isPlaying = true;
  bool _isInitialized = false;

  // Overlays
  String? _activeText;
  Color _activeTextColor = const Color(0xFFFFD700);
  late VideoFilterItem _activeFilterItem;
  double _filterIntensity = 1.0;
  String? _activeEffect;
  // The text and filter overlay, captured as a picture for the server when posting.
  final _layerKey = GlobalKey();

  // Adjustments
  double _brightness = 0.0;
  double _contrast = 1.0;

  // The chosen song, played in step with the video. The server mixes it the same way:
  // the song starts with the video and loops if the video is longer.
  AudioPlayer? _music;
  String? _musicUrl; // song loaded in [_music]
  bool _musicLoading = false;
  bool _musicSyncBusy = false;
  DateTime? _lastMusicSyncAt;

  @override
  void initState() {
    super.initState();
    _state = widget.creationState;
    _activeText = _state.textOverlay;
    _activeTextColor = _state.textOverlayColor;
    final camEffect = _state.activeEffectName;
    _activeEffect = (camEffect == null || camEffect == 'none') ? null : camEffect;
    _activeFilterItem = VideoFilterRepository.filters.firstWhere(
      (f) => f.name.toLowerCase() == _state.filterName.toLowerCase() || f.id.toLowerCase() == _state.filterName.toLowerCase(),
      // No match: start with no filter (the server applies whatever is picked here).
      orElse: () => VideoFilterRepository.filters.first,
    );
    _initVideo().then((_) {
      // Applies the video-sound level, and starts a song picked on the camera screen.
      if (mounted) _applyMusicChoice();
    });
  }

  Future<void> _initVideo() async {
    try {
      final path = _state.effectivePath;
      if (kIsWeb || path.startsWith('blob:') || path.startsWith('http')) {
        _controller = videoControllerFor(path, preferPlatformView: true);
      } else if (await _state.videoFile.exists() && (await _state.videoFile.length()) > 0) {
        _controller = videoControllerFor(_state.videoFile.path, preferPlatformView: true);
      } else if (path.isNotEmpty) {
        _controller = videoControllerFor(path, preferPlatformView: true);
      } else {
        _controller = videoControllerFor(AppAssets.video1, preferPlatformView: true);
      }

      await _controller!.initialize();
      await _controller!.setLooping(true);
      await _controller!.setPlaybackSpeed(_state.playbackSpeed);
      await _controller!.play();

      _controller!.addListener(_onVideoTick);

      if (mounted) {
        setState(() {
          _isInitialized = true;
          _isPlaying = true;
          // An untouched trim ended at the placeholder length: make it the whole video.
          final untrimmed = _state.trimEnd == _state.duration;
          _state.duration = _controller!.value.duration;
          if (untrimmed || _state.trimEnd == Duration.zero || _state.trimEnd > _state.duration) {
            _state.trimEnd = _state.duration;
          }
        });
      }
    } catch (e) {
      debugPrint('VideoEditorScreen init error: $e');
      // If error occurred and not web, try networkUrl
      try {
        final path = _state.effectivePath;
        if (path.isNotEmpty) {
          _controller = VideoPlayerController.networkUrl(Uri.parse(path));
          await _controller!.initialize();
          await _controller!.setLooping(true);
          await _controller!.play();
          _controller!.addListener(_onVideoTick);
          if (mounted) {
            setState(() {
              _isInitialized = true;
              _isPlaying = true;
              _state.duration = _controller!.value.duration;
              _state.trimEnd = _state.duration;
            });
            return;
          }
        }
      } catch (_) {}

      // Fallback only if all else fails
      _controller = VideoPlayerController.asset(AppAssets.video1);
      await _controller!.initialize();
      await _controller!.setLooping(true);
      await _controller!.play();
      _controller!.addListener(_onVideoTick);
      if (mounted) {
        setState(() {
          _isInitialized = true;
          _state.duration = _controller!.value.duration;
          _state.trimEnd = _state.duration;
        });
      }
    }
  }

  DateTime? _lastTrimSeekAt;

  void _onVideoTick() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;

    // Loop within trim boundaries only when range is valid, throttled to prevent seek loops
    if (_state.trimEnd > _state.trimStart && _state.trimEnd.inMilliseconds > 200) {
      final now = DateTime.now();
      final canSeek = _lastTrimSeekAt == null ||
          now.difference(_lastTrimSeekAt!).inMilliseconds >= 250;
      if (canSeek &&
          (c.value.position >= _state.trimEnd || c.value.position < _state.trimStart)) {
        _lastTrimSeekAt = now;
        c.seekTo(_state.trimStart);
        _lastMusicSyncAt = null; // move the song with the jump
      }
    }

    _syncMusic(c);
    if (mounted) setState(() {});
  }

  /// Where the song should be for the video's current spot.
  Duration _musicPositionFor(Duration videoPos) {
    final lengthMs = ((_state.selectedMusic?.durationSeconds ?? 0) * 1000).round();
    if (lengthMs <= 0) return videoPos;
    return Duration(milliseconds: videoPos.inMilliseconds % lengthMs);
  }

  /// Loads the chosen song (or stops it) and sets both volumes like the server mix.
  Future<void> _applyMusicChoice() async {
    final track = _state.selectedMusic;
    final c = _controller;
    // The server applies the video-sound level with or without a song.
    if (c != null && c.value.isInitialized) {
      await c.setVolume(_state.originalVolume);
    }
    if (track == null) {
      _musicUrl = null;
      await _music?.stop();
      return;
    }
    final player = _music ??= AudioPlayer();
    await player.setVolume(_state.musicVolume);
    if (_musicUrl == track.url) return;
    _musicLoading = true;
    try {
      await player.stop();
      _musicUrl = null;
      await player.setReleaseMode(ReleaseMode.loop);
      // Played from a file on the phone: jumping with the video is instant that way.
      final file = await MusicCache.fileFor(track);
      if (!mounted || _state.selectedMusic?.id != track.id) return; // changed meanwhile
      await player.setSource(DeviceFileSource(file.path));
      _musicUrl = track.url;
      _lastMusicSyncAt = null;
    } catch (_) {
      _musicUrl = null;
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Could not play this song here. It will still be added when you post.')),
        );
      }
    } finally {
      _musicLoading = false;
    }
    final v = _controller;
    if (v != null && v.value.isInitialized) _syncMusic(v, force: true);
  }

  /// Keeps the song playing, paused and placed with the video. Checked about once a second.
  void _syncMusic(VideoPlayerController c, {bool force = false}) {
    final player = _music;
    if (player == null || _musicUrl == null || _musicLoading || _previewHidden || _musicSyncBusy) return;
    final now = DateTime.now();
    if (!force && _lastMusicSyncAt != null && now.difference(_lastMusicSyncAt!).inMilliseconds < 1000) return;
    _lastMusicSyncAt = now;
    _musicSyncBusy = true;
    unawaited(() async {
      try {
        if (!c.value.isPlaying) {
          if (player.state == PlayerState.playing) await player.pause();
          return;
        }
        if (player.state != PlayerState.playing) {
          // Start first, then place it: playing never waits on the jump.
          await player.resume();
          await player.seek(_musicPositionFor(c.value.position));
          return;
        }
        final at = await player.getCurrentPosition();
        final want = _musicPositionFor(c.value.position);
        if (at == null || (at - want).inMilliseconds.abs() > 350) await player.seek(want);
      } catch (e) {
        debugPrint('Editor music sync: $e');
      } finally {
        _musicSyncBusy = false;
      }
    }());
  }

  @override
  void dispose() {
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    _music?.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    HapticFeedback.lightImpact();
    _lastMusicSyncAt = null;
    setState(() {
      if (c.value.isPlaying) {
        c.pause();
        _isPlaying = false;
      } else {
        c.play();
        _isPlaying = true;
      }
    });
  }

  // Tool Modals
  void _openMusic() {
    MusicPickerSheet.show(
      context,
      initialTrack: _state.selectedMusic,
      initialOriginalVolume: _state.originalVolume,
      initialMusicVolume: _state.musicVolume,
      onApply: (track, origVol, musicVol) {
        setState(() {
          _state.setMusic(track);
          _state.originalVolume = origVol;
          _state.musicVolume = musicVol;
        });
        _applyMusicChoice();
      },
    );
  }

  void _openTextDialog() {
    final textCtl = TextEditingController(text: _activeText ?? '');
    Color pickedColor = _activeTextColor;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDlgState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF161338),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              title: const Text('Add Text Overlay', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: textCtl,
                    autofocus: true,
                    style: TextStyle(color: pickedColor, fontSize: 16, fontWeight: FontWeight.w700),
                    decoration: InputDecoration(
                      hintText: 'Type something cool...',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: Colors.black26,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      for (final c in [
                        const Color(0xFFFFD700),
                        Colors.white,
                        const Color(0xFFFF2A85),
                        const Color(0xFF00E5FF),
                        const Color(0xFF9D4EDD),
                      ])
                        GestureDetector(
                          onTap: () => setDlgState(() => pickedColor = c),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(color: pickedColor == c ? Colors.white : Colors.transparent, width: 2.5),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              actions: [
                if (_activeText != null)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _activeText = null;
                        _state.textOverlay = null;
                      });
                      Navigator.of(ctx).pop();
                    },
                    child: const Text('Remove', style: TextStyle(color: Colors.redAccent)),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
                ),
                ElevatedButton(
                  onPressed: () {
                    final t = textCtl.text.trim();
                    setState(() {
                      _activeText = t.isEmpty ? null : t;
                      _activeTextColor = pickedColor;
                      _state.textOverlay = _activeText;
                      _state.textOverlayColor = pickedColor;
                    });
                    Navigator.of(ctx).pop();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF9D4EDD),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: const Text('Apply', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _openFiltersSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF131526),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 38, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Video Filters & FX',
                          style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800),
                        ),
                        if (!_activeFilterItem.isOriginal)
                          Text(
                            '${(_filterIntensity * 100).round()}%',
                            style: const TextStyle(color: LuxeColors.gold, fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                      ],
                    ),
                    if (!_activeFilterItem.isOriginal) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(Icons.tune_rounded, color: Color(0xFFFF2A85), size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                activeTrackColor: const Color(0xFFFF2A85),
                                inactiveTrackColor: Colors.white12,
                                thumbColor: Colors.white,
                                trackHeight: 3.0,
                              ),
                              child: Slider(
                                value: _filterIntensity,
                                min: 0.1,
                                max: 1.0,
                                onChanged: (val) {
                                  setModalState(() => _filterIntensity = val);
                                  setState(() {
                                    _filterIntensity = val;
                                    _state.colorFilter = _activeFilterItem.getColorFilter(val);
                                  });
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 106,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: VideoFilterRepository.filters.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 14),
                        itemBuilder: (context, i) {
                          final item = VideoFilterRepository.filters[i];
                          final isSelected = _activeFilterItem.id == item.id;

                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setModalState(() {
                                _activeFilterItem = item;
                              });
                              setState(() {
                                _activeFilterItem = item;
                                _state.filterName = item.name;
                                _state.colorFilter = item.getColorFilter(_filterIntensity);
                              });
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  width: 58,
                                  height: 58,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: isSelected ? const Color(0xFFFF2A85) : Colors.white24,
                                      width: isSelected ? 2.8 : 1.2,
                                    ),
                                    boxShadow: isSelected
                                        ? [
                                            BoxShadow(
                                              color: item.previewColor.withValues(alpha: 0.6),
                                              blurRadius: 12,
                                              spreadRadius: 1,
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: ClipOval(
                                    child: ColorFiltered(
                                      colorFilter: item.getColorFilter(1.0) ??
                                          const ColorFilter.mode(Colors.transparent, BlendMode.multiply),
                                      child: Image.network(
                                        item.coverUrl,
                                        fit: BoxFit.cover,
                                        cacheWidth: 140,
                                        cacheHeight: 140,
                                        errorBuilder: (_, _, _) => Container(
                                          color: const Color(0xFF1B1638),
                                          child: Icon(Icons.auto_awesome_rounded, color: item.previewColor, size: 22),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item.name.length > 13 ? '${item.name.substring(0, 11)}...' : item.name,
                                  style: TextStyle(
                                    color: isSelected ? const Color(0xFFFF2A85) : Colors.white70,
                                    fontSize: 10.5,
                                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 2),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: item.previewColor.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    item.category,
                                    style: TextStyle(
                                      color: item.previewColor,
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// The same effects as the camera's Effects button.
  void _openEffectsSheet() {
    EffectsBottomSheet.show(
      context,
      activeEffectId: _activeEffect ?? 'none',
      onSelectEffect: (id) {
        setState(() {
          _activeEffect = (id == null || id == 'none') ? null : id;
          _state.activeEffectName = _activeEffect;
        });
      },
    );
  }

  String get _activeEffectLabel {
    for (final e in EffectsBottomSheet.effects) {
      if (e.id == _activeEffect) return e.name;
    }
    return _activeEffect ?? '';
  }

  /// Video sound (works with or without a song) and the song's volume.
  void _openVolumeSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF131526),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final hasMusic = _state.selectedMusic != null;
          final muted = _state.originalVolume <= 0.001;
          void setOriginal(double v) {
            setSheet(() {});
            setState(() => _state.originalVolume = v);
            _controller?.setVolume(v);
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('Volume', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(muted ? Icons.volume_off_rounded : Icons.videocam_rounded,
                          color: muted ? Colors.white38 : const Color(0xFF9D4EDD), size: 20),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text('Video sound', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                      ),
                      Text(muted ? 'Off' : '${(_state.originalVolume * 100).round()}%',
                          style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      const SizedBox(width: 6),
                      Switch(
                        key: const ValueKey('video_sound_switch'),
                        value: !muted,
                        activeThumbColor: const Color(0xFF9D4EDD),
                        onChanged: (on) => setOriginal(on ? 1.0 : 0.0),
                      ),
                    ],
                  ),
                  Slider(
                    value: _state.originalVolume.clamp(0.0, 1.0),
                    activeColor: const Color(0xFF9D4EDD),
                    onChanged: setOriginal,
                  ),
                  if (hasMusic) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.music_note_rounded, color: LuxeColors.gold, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Music · ${_state.selectedMusic!.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text('${(_state.musicVolume * 100).round()}%', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                    Slider(
                      value: _state.musicVolume.clamp(0.0, 1.0),
                      activeColor: LuxeColors.gold,
                      onChanged: (v) {
                        setSheet(() {});
                        setState(() => _state.musicVolume = v);
                        _music?.setVolume(v);
                      },
                    ),
                  ] else
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text('Add a song with Music to set its volume here.',
                          style: TextStyle(color: Colors.white38, fontSize: 12)),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openSpeedSelector() {
    final speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF131526),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 36, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 14),
                const Text('Playback Speed', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final s in speeds)
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _state.playbackSpeed = s;
                            _controller?.setPlaybackSpeed(s);
                          });
                          Navigator.of(ctx).pop();
                        },
                        child: Container(
                          width: 48,
                          height: 38,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            gradient: _state.playbackSpeed == s
                                ? const LinearGradient(colors: [Color(0xFF9D4EDD), Color(0xFFFF2A85)])
                                : null,
                            color: _state.playbackSpeed == s ? null : Colors.white10,
                            border: Border.all(
                              color: _state.playbackSpeed == s ? const Color(0xFFFF2A85) : Colors.white24,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${s}x',
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openAdjustDialog() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF131526),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setAdjState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 36, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
                    const SizedBox(height: 14),
                    const Text('Adjust Video Attributes', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Icon(Icons.brightness_6_rounded, color: LuxeColors.gold, size: 20),
                        const SizedBox(width: 10),
                        const Expanded(child: Text('Brightness', style: TextStyle(color: Colors.white, fontSize: 13))),
                        Text('${(_brightness * 100).toInt()}%', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                    Slider(
                      value: _brightness,
                      min: -0.5,
                      max: 0.5,
                      activeColor: LuxeColors.gold,
                      onChanged: (v) {
                        setAdjState(() => _brightness = v);
                        setState(() => _state.brightness = v);
                      },
                    ),
                    Row(
                      children: [
                        const Icon(Icons.contrast_rounded, color: Color(0xFF00E5FF), size: 20),
                        const SizedBox(width: 10),
                        const Expanded(child: Text('Contrast', style: TextStyle(color: Colors.white, fontSize: 13))),
                        Text('${(_contrast * 100).toInt()}%', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ),
                    Slider(
                      value: _contrast,
                      min: 0.5,
                      max: 1.5,
                      activeColor: const Color(0xFF00E5FF),
                      onChanged: (v) {
                        setAdjState(() => _contrast = v);
                        setState(() => _state.contrast = v);
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  bool _previewHidden = false;

  bool get _hasLayer =>
      (_activeText != null && _activeText!.isNotEmpty) ||
      (_activeFilterItem.overlayType != 'none' && _filterIntensity > 0.05);

  /// The text and filter overlay as a 720-wide PNG, or null when there is nothing to add.
  Future<Uint8List?> _captureLayer() async {
    if (!_hasLayer) return null;
    try {
      final box = _layerKey.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary || !box.hasSize || box.size.width <= 0) return null;
      final image = await box.toImage(pixelRatio: 720 / box.size.width);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<void> _onNext() async {
    await _controller?.pause();
    await _music?.pause();
    if (!mounted) return;
    // What the server bakes into the reel: the filter's numbers and the picture layer.
    _state.colorMatrix = _activeFilterItem.blendedMatrix(_filterIntensity);
    _state.overlayPng = await _captureLayer();
    if (!mounted) return;
    setState(() => _previewHidden = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PostVideoScreen(creationState: _state)),
    );
    if (mounted) setState(() => _previewHidden = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final isReady = _isInitialized && c != null && c.value.isInitialized;

    final filter = _activeFilterItem.getColorFilter(_filterIntensity);

    return Scaffold(
      backgroundColor: const Color(0xFF0B0E17),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E17),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14, top: 10, bottom: 10),
            child: GestureDetector(
              onTap: _onNext,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF9D4EDD), Color(0xFFFF2A85)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFF2A85).withValues(alpha: 0.45),
                      blurRadius: 10,
                      spreadRadius: 1,
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Next',
                      style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                    ),
                    SizedBox(width: 4),
                    Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 15),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Center Video Preview with interactive overlays (Matching Image 3)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: const Color(0x449D4EDD), width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF9D4EDD).withValues(alpha: 0.22),
                            blurRadius: 18,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: GestureDetector(
                          onTap: _togglePlayPause,
                          behavior: HitTestBehavior.opaque,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (isReady && _previewHidden)
                                const ColoredBox(color: Colors.black)
                              else if (isReady)
                                ColorFiltered(
                                  colorFilter: filter ?? const ColorFilter.mode(Colors.transparent, BlendMode.multiply),
                                  child: FittedBox(
                                    fit: BoxFit.cover,
                                    child: SizedBox(
                                      width: c.value.size.width > 0 ? c.value.size.width : 360,
                                      height: c.value.size.height > 0 ? c.value.size.height : 640,
                                      child: VideoPlayer(c),
                                    ),
                                  ),
                                )
                              else
                                const Center(
                                  child: CircularProgressIndicator(color: Color(0xFFFF2A85)),
                                ),

                              // The filter overlay and the text: one layer, captured as a picture
                              // when posting so the server adds it to the reel.
                              Positioned.fill(
                                child: RepaintBoundary(
                                  key: _layerKey,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      // Active Video Filter AR / Atmospheric Overlay
                                      if (_activeFilterItem.overlayType != 'none')
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            child: VideoFilterOverlay(
                                              overlayType: _activeFilterItem.overlayType,
                                              intensity: _filterIntensity,
                                            ),
                                          ),
                                        ),

                                      // Text Overlay Badge
                                      if (_activeText != null && _activeText!.isNotEmpty)
                                        Positioned(
                                          top: 40,
                                          left: 20,
                                          right: 20,
                                          child: Center(
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                              decoration: BoxDecoration(
                                                color: Colors.black.withValues(alpha: 0.6),
                                                borderRadius: BorderRadius.circular(16),
                                                border: Border.all(color: _activeTextColor.withValues(alpha: 0.7), width: 1.2),
                                              ),
                                              child: Text(
                                                _activeText!,
                                                style: TextStyle(
                                                  color: _activeTextColor,
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                  shadows: const [Shadow(color: Colors.black87, blurRadius: 4)],
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),

                              // The camera's effects, drawn over the preview
                              if (_activeEffect != null)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CameraEffectsOverlay(activeEffectId: _activeEffect),
                                  ),
                                ),

                              // Play/Pause Overlay Icon
                              if (!_isPlaying)
                                Center(
                                  child: Container(
                                    width: 58,
                                    height: 58,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.black.withValues(alpha: 0.65),
                                    ),
                                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                                  ),
                                ),

                              // Music Pill Badge (if music attached)
                              if (_state.selectedMusicTitle != null)
                                Positioned(
                                  top: 10,
                                  left: 12,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xCC131526),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: LuxeColors.gold.withValues(alpha: 0.6)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.music_note_rounded, color: LuxeColors.gold, size: 14),
                                        const SizedBox(width: 4),
                                        Text(
                                          _state.selectedMusicTitle!,
                                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                              // Active Effect Overlay indicator
                              if (_activeEffect != null)
                                Positioned(
                                  top: 10,
                                  right: 12,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xCC9D4EDD),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      _activeEffectLabel,
                                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ),

                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Timeline & Trim Section (Matching Image 3)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              child: EditorTrimTimeline(
                totalDuration: _state.duration,
                currentPosition: c?.value.position ?? Duration.zero,
                trimStart: _state.trimStart,
                trimEnd: _state.trimEnd,
                onTrimChanged: (start, end) {
                  setState(() {
                    _state.trimStart = start;
                    _state.trimEnd = end;
                  });
                  _controller?.seekTo(start);
                  _lastMusicSyncAt = null;
                },
              ),
            ),

            // Editing tools: two even rows of four.
            Container(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
              decoration: const BoxDecoration(
                color: Color(0xFF101222),
                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                border: Border(top: BorderSide(color: Color(0x22FFFFFF))),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _toolRow([
                    _buildToolButton(
                      icon: Icons.content_cut_rounded,
                      label: 'Trim',
                      iconColor: const Color(0xFFFF2A85),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Drag left and right handles on the timeline strip above to trim.'),
                            duration: Duration(seconds: 2),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                    ),
                    _buildToolButton(
                      icon: Icons.music_note_rounded,
                      label: 'Music',
                      iconColor: const Color(0xFF00E5FF),
                      badge: _state.selectedMusicTitle != null ? 'ON' : null,
                      onTap: _openMusic,
                    ),
                    _buildToolButton(
                      icon: Icons.title_rounded,
                      label: 'Text',
                      iconColor: const Color(0xFFFFD700),
                      badge: _activeText != null ? '✓' : null,
                      onTap: _openTextDialog,
                    ),
                    _buildToolButton(
                      icon: Icons.auto_awesome_rounded,
                      label: 'Effects',
                      iconColor: const Color(0xFF9D4EDD),
                      badge: _activeEffect != null ? 'ON' : null,
                      onTap: _openEffectsSheet,
                    ),
                  ]),
                  const SizedBox(height: 14),
                  _toolRow([
                    _buildToolButton(
                      icon: Icons.palette_outlined,
                      label: 'Filters',
                      iconColor: const Color(0xFF00E676),
                      onTap: _openFiltersSheet,
                    ),
                    _buildToolButton(
                      icon: Icons.tune_rounded,
                      label: 'Adjust',
                      iconColor: const Color(0xFF40C4FF),
                      onTap: _openAdjustDialog,
                    ),
                    _buildToolButton(
                      icon: _state.originalVolume <= 0.001 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                      label: 'Volume',
                      iconColor: const Color(0xFFFFB300),
                      badge: _state.originalVolume <= 0.001 ? 'OFF' : null,
                      onTap: _openVolumeSheet,
                    ),
                    _buildToolButton(
                      icon: Icons.speed_rounded,
                      label: 'Speed',
                      iconColor: const Color(0xFFE040FB),
                      badge: _state.playbackSpeed == 1.0 ? null : '${_state.playbackSpeed}x',
                      onTap: _openSpeedSelector,
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Four tools sharing the width equally, so every row lines up.
  Widget _toolRow(List<Widget> tools) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final t in tools) Expanded(child: Center(child: t))],
      );

  Widget _buildToolButton({
    required IconData icon,
    required String label,
    required Color iconColor,
    String? badge,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: const Color(0x441E1A3C),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: badge != null ? iconColor : Colors.white12,
                width: badge != null ? 1.4 : 1,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(icon, color: iconColor, size: 23),
                if (badge != null)
                  Positioned(
                    top: 2,
                    right: 2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF2A85),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            style: const TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
