import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/services/face_effects.dart';
import 'package:tivoo/features/broadcast/domain/models/live_filter.dart';

void main() {
  test('sticker ids match the Android engine', () {
    expect(FaceSticker.values.map((s) => s.id).toList(), [
      'none', 'crown', 'bunny', 'cat', 'dog', 'halo', 'devil', 'flowers', 'glasses', 'hearts',
    ]);
  });

  test('an effect is on with a sticker or some beauty', () {
    expect(FaceEffect.off.isOn, isFalse);
    expect(const FaceEffect(sticker: FaceSticker.crown).isOn, isTrue);
    expect(const FaceEffect(beauty: 0.5).isOn, isTrue);
    expect(const FaceEffect(beauty: 0.005).isOn, isFalse);
  });

  test('beauty stays between 0 and 1', () {
    expect(FaceEffect.off.copyWith(beauty: 1.7).beauty, 1.0);
    expect(FaceEffect.off.copyWith(beauty: -2).beauty, 0.0);
    final e = const FaceEffect(beauty: 0.4).copyWith(sticker: FaceSticker.dog);
    expect(e, const FaceEffect(sticker: FaceSticker.dog, beauty: 0.4));
  });

  test('status line says where the engine stops', () {
    expect(describeStatus({'attach': 'camera not found'}), 'Engine: not connected (camera not found)');
    expect(describeStatus({'attach': 'ok', 'seen': 0}), 'Engine: no camera frames yet');
    expect(describeStatus({'attach': 'waiting'}), 'Engine: ready');
    expect(
      describeStatus({'attach': 'ok', 'seen': 120, 'drawn': 118, 'faces': 1, 'shared': true}),
      'Engine: shared camera · 118 of 120 frames drawn · 1 face found',
    );
    expect(
      describeStatus({'attach': 'ok', 'seen': 50, 'drawn': 0, 'error': 'IllegalAccessError: x'}),
      'Engine: 0 of 50 frames drawn · error: IllegalAccessError: x',
    );
  });

  test('one filter list: colour filters for Post, frames only on Live', () {
    expect(LiveFilter.colorFilters.map((f) => f.id).toList(),
        ['none', 'warm', 'cool', 'vintage', 'mono', 'glow', 'soft']);
    expect(LiveFilter.none.hasColor, isFalse);
    expect(LiveFilter.frameGold.hasColor, isFalse);
    expect(LiveFilter.warm.hasColor, isTrue);
  });

  test('filter strength blends towards no change', () {
    expect(LiveFilter.warm.blendedMatrix(0), isNull);
    expect(LiveFilter.warm.blendedMatrix(1), LiveFilter.warm.matrix);
    final half = LiveFilter.warm.blendedMatrix(0.5)!;
    expect(half[0], closeTo(1.05, 1e-9)); // 1 + (1.10 - 1) / 2
    expect(half[4], closeTo(4, 1e-9)); // red offset 8 halved
  });

  test('engine gets the 3x3 colour part and offsets in 0..1', () {
    final m = LiveFilter.mono.engineMatrix(1)!;
    expect(m.length, 12);
    expect(m.sublist(0, 3), [0.2126, 0.7152, 0.0722]);
    expect(m.sublist(9), [0, 0, 0]);
    final warm = LiveFilter.warm.engineMatrix(1)!;
    expect(warm[9], closeTo(8 / 255, 1e-9));
    expect(warm[11], closeTo(-4 / 255, 1e-9));
    expect(LiveFilter.frameNeon.engineMatrix(1), isNull);
  });

  test('a colour filter turns the engine on; the Effects button follows only sticker and beauty', () {
    const e = FaceEffect(filter: LiveFilter.cool);
    expect(e.isOn, isTrue);
    expect(e.hasFaceEffect, isFalse);
    expect(const FaceEffect(filter: LiveFilter.frameGold).isOn, isFalse);
    expect(const FaceEffect(filter: LiveFilter.cool, filterStrength: 0).isOn, isFalse);
    final sent = e.toEngine(lowEnd: true);
    expect(sent['sticker'], 'none');
    expect(sent['lowEnd'], true);
    expect((sent['filter'] as List).length, 12);
    expect(FaceEffect.off.toEngine()['filter'], isNull);
  });

  test('recording result reads the engine answer', () {
    final r = EngineRecording.fromMap({'ok': true, 'path': '/tmp/a.mp4', 'frames': 90});
    expect(r.ok, isTrue);
    expect(r.path, '/tmp/a.mp4');
    expect(r.frames, 90);
    expect(EngineRecording.fromMap(null).ok, isFalse);
  });

  test('status line shows the time per frame', () {
    expect(
      describeStatus({'attach': 'ok', 'seen': 10, 'drawn': 10, 'ms': 3.25}),
      'Engine: 10 of 10 frames drawn · 3.3 ms a frame',
    );
  });
}
