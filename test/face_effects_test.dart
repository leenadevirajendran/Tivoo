import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/services/face_effects.dart';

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
    expect(
      describeStatus({'attach': 'ok', 'seen': 120, 'drawn': 118, 'faces': 1, 'shared': true}),
      'Engine: shared camera · 118 of 120 frames drawn · 1 face found',
    );
    expect(
      describeStatus({'attach': 'ok', 'seen': 50, 'drawn': 0, 'error': 'IllegalAccessError: x'}),
      'Engine: 0 of 50 frames drawn · error: IllegalAccessError: x',
    );
  });
}
