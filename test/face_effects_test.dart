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
}
