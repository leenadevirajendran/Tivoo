import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/explore/presentation/controllers/background_upload_controller.dart';

void main() {
  test('a post uploads in the background, reporting progress, then shows Posted', () async {
    final c = BackgroundUploadController();
    final gate = Completer<void>();
    late void Function(double, String) report;

    final started = c.start(UploadJob(
      video: File('v.mp4'),
      run: (r) {
        report = r;
        return gate.future;
      },
    ));
    expect(started, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(c.state!.phase, UploadPhase.working);

    report(0.45, 'Uploading…');
    expect(c.state!.progress, 0.45);
    expect(c.state!.status, 'Uploading…');

    // A second post waits until this one is done.
    expect(c.start(UploadJob(video: File('w.mp4'), run: (_) async {})), isFalse);

    gate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(c.state!.phase, UploadPhase.done);
    c.dispose();
  });

  test('a failed post can be retried', () async {
    final c = BackgroundUploadController();
    var attempts = 0;
    c.start(UploadJob(
      video: File('v.mp4'),
      run: (_) async {
        attempts++;
        if (attempts == 1) throw const SocketException('offline');
      },
    ));
    await Future<void>.delayed(Duration.zero);
    expect(c.state!.phase, UploadPhase.failed);
    expect(c.state!.error, isNotEmpty);

    c.retry();
    await Future<void>.delayed(Duration.zero);
    expect(attempts, 2);
    expect(c.state!.phase, UploadPhase.done);
    c.dispose();
  });
}
