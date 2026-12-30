// Editor changes sent with the upload so the server bakes them into the reel.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tivoo/features/explore/data/remote_posts_repository.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/video_creator/domain/models/reel_edits.dart';
import 'package:tivoo/features/video_creator/presentation/widgets/video_filters.dart';

void main() {
  const full = Duration(seconds: 30);

  test('an untouched video sends no edits', () {
    final edits = ReelEdits.from(duration: full, trimStart: Duration.zero, trimEnd: full);
    expect(edits.isEmpty, isTrue);
    expect(edits.toFields(), isEmpty);
    // A few milliseconds off the end is still "untouched".
    expect(ReelEdits.from(duration: full, trimStart: Duration.zero, trimEnd: full - const Duration(milliseconds: 20)).isEmpty,
        isTrue);
  });

  test('trim, speed and filter become form fields', () {
    final edits = ReelEdits.from(
      duration: full,
      trimStart: const Duration(milliseconds: 1500),
      trimEnd: const Duration(seconds: 12),
      speed: 1.5,
      colorMatrix: [1.1, 0, 0, 0, 12, 0, 1, 0, 0, 4.25, 0, 0, 0.9, 0, -6, 0, 0, 0, 1, 0],
    );
    expect(edits.toFields(), {
      'trim_start_ms': '1500',
      'trim_end_ms': '12000',
      'speed': '1.50',
      'color_matrix': '[1.1,0,0,0,12,0,1,0,0,4.25,0,0,0.9,0,-6,0,0,0,1,0]',
    });
  });

  test('the filter numbers follow the intensity, and Original sends none', () {
    final original = VideoFilterRepository.filters.first;
    expect(original.blendedMatrix(1.0), isNull);
    final other = VideoFilterRepository.filters[1];
    final half = other.blendedMatrix(0.5)!;
    expect(half[4], closeTo(other.matrix[4] / 2, 1e-9));
    expect(half[0], closeTo(1 + (other.matrix[0] - 1) / 2, 1e-9));
    expect(other.blendedMatrix(0.0), isNull);
  });

  test('upload sends the edits and the text layer', () async {
    late String body;
    final client = MockClient((req) async {
      body = String.fromCharCodes(req.bodyBytes);
      return http.Response('{"id":"v1","videoUrl":"/media/v1.mp4"}', 201);
    });
    final repo = RemotePostsRepository('https://api.tivoo.in', client: client);
    final dir = await Directory.systemTemp.createTemp('edits_upload');
    addTearDown(() => dir.delete(recursive: true));
    final video = File('${dir.path}/v.mp4')..writeAsBytesSync([0, 0, 0, 1]);

    await repo.uploadVideo(
      video: video,
      token: 'test-token',
      author: const PostAuthor(id: 'u1', name: 'A', username: 'a', avatar: ''),
      edits: ReelEdits(trimEndMs: 8000, speed: 2.0, overlayPng: Uint8List.fromList([137, 80, 78, 71])),
    );

    expect(body, contains('name="trim_end_ms"\r\n\r\n8000'));
    expect(body, contains('name="speed"\r\n\r\n2.00'));
    expect(body, contains('name="overlay"; filename="overlay.png"'));
    expect(body, isNot(contains('name="trim_start_ms"')));
  });
}
