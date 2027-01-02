import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Centralized audio service for realistic live stream gift sound effects
class GiftSoundService {
  GiftSoundService._() {
    _init();
  }

  static final GiftSoundService instance = GiftSoundService._();

  AudioPlayer? _player;
  bool _isMuted = false;
  int _playSessionId = 0;

  bool get isMuted => _isMuted;
  set isMuted(bool val) {
    _isMuted = val;
    if (_isMuted) stop();
  }

  void _init() {
    try {
      _player = AudioPlayer();
      _player?.setReleaseMode(ReleaseMode.stop);
    } catch (e) {
      debugPrint('GiftSoundService init error: $e');
    }
  }

  /// Sound file (under assets/) for a gift category. Premium gifts each have their own
  /// full-length track in sounds/gift/; small gifts use the short sounds.
  static String soundFor(String category) {
    switch (category.toLowerCase()) {
      case 'fox':
        return 'sounds/gift/sound_fox.m4a';
      case 'dragon':
        return 'sounds/gift/sound_dragon.m4a';
      case 'bunny':
        return 'sounds/gift/sound_bunny.m4a';
      case 'target':
        return 'sounds/gift/sound_target.m4a';
      case 'lion':
        return 'sounds/gift/sound_lion.m4a';
      case 'horse':
        return 'sounds/gift/sound_horse.m4a';
      case 'car':
        return 'sounds/gift/sound_car.m4a';
      case 'rocket':
        return 'sounds/gift/sound_rocket.m4a';
      case 'yacht':
        return 'sounds/gift/sound_yacht.m4a';
      case 'whale':
      case 'dolphin':
        return 'sounds/gift/sound_ocean_dolphin.m4a';
      case 'wings':
        return 'sounds/gift/sound_diamond_wings.m4a';
      case 'angel_vehicle':
        return 'sounds/gift/sound_angel_vehicle.m4a';
      case 'crown':
        return 'sounds/gift/sound_crown.m4a';
      case 'throne':
        return 'sounds/gift/sound_throne.m4a';
      case 'castle':
        return 'sounds/gift/sound_love_castle.m4a';
      case 'roses':
        return 'sounds/gift/sound_roses.m4a';
      case 'diamond':
      case 'meteor':
      case 'shower':
        return 'sounds/sound_diamond.m4a';
      case 'rose':
      case 'flowers':
      case 'flower':
      case 'chariot':
        return 'sounds/sound_rose.m4a';
      case 'world_tour':
      case 'tour':
        return 'sounds/sound_castle.m4a';
      case 'love':
      case 'tiki':
        return 'sounds/sound_love.m4a';
      case 'kitty':
      case 'teddy':
      case 'cat':
      case 'panda':
        return 'sounds/sound_kitty.m4a';
      case 'cake':
        return 'sounds/sound_cake.m4a';
      default:
        return 'sounds/sound_generic.m4a';
    }
  }

  /// Plays the authentic sound effect corresponding to the active gift category
  Future<void> playGiftSound(String category) async {
    if (_isMuted) return;

    final sessionId = ++_playSessionId;
    try {
      _player ??= AudioPlayer();
      _player?.setReleaseMode(ReleaseMode.stop);

      final soundFile = soundFor(category);

      if (_playSessionId != sessionId) return;

      // In browsers, directly set source and play without calling stop() immediately beforehand
      await _player?.play(AssetSource(soundFile), volume: 1.0);
    } catch (e) {
      // Ignored for harmless browser playback interruption
      if (!kIsWeb) {
        debugPrint('GiftSoundService non-critical play note: $e');
      }
    }
  }

  /// Stops current playing audio immediately (e.g. when skipped or overlay closed)
  Future<void> stop() async {
    _playSessionId++;
    try {
      await _player?.stop();
    } catch (_) {}
  }

  void dispose() {
    _player?.dispose();
    _player = null;
  }
}
