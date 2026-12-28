import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../profile/data/local_drafts_repository.dart';
import 'posts_controller.dart';

enum UploadPhase { working, done, failed }

/// One post being uploaded while the user keeps using the app.
class BackgroundUpload {
  const BackgroundUpload({
    required this.phase,
    required this.progress,
    required this.status,
    this.thumbnail,
    this.error,
  });

  final UploadPhase phase;

  /// 0 to 1.
  final double progress;
  final String status;
  final File? thumbnail;
  final String? error;

  BackgroundUpload copyWith({UploadPhase? phase, double? progress, String? status, String? error}) =>
      BackgroundUpload(
        phase: phase ?? this.phase,
        progress: progress ?? this.progress,
        status: status ?? this.status,
        thumbnail: thumbnail,
        error: error,
      );
}

/// What to upload, kept so a failed post can be retried or saved as a draft.
class UploadJob {
  const UploadJob({
    required this.video,
    required this.run,
    this.thumbnail,
    this.caption = '',
    this.duration,
  });

  final File video;
  final File? thumbnail;
  final String caption;
  final Duration? duration;

  /// Does the upload, reporting progress (0 to 1) and a short status line.
  final Future<void> Function(void Function(double progress, String status) report) run;
}

/// Posts upload in the background: the Post screen closes at once and a small bar shows
/// "Posting… 45%", then "Posted", or "Couldn't post" with Retry / Save to drafts.
class BackgroundUploadController extends StateNotifier<BackgroundUpload?> {
  BackgroundUploadController() : super(null);

  UploadJob? _job;
  Timer? _hideTimer;

  bool get isBusy => state?.phase == UploadPhase.working;

  /// Starts [job] unless another post is still uploading. Returns false if busy.
  bool start(UploadJob job) {
    if (isBusy) return false;
    _hideTimer?.cancel();
    _job = job;
    unawaited(_run(job));
    return true;
  }

  Future<void> _run(UploadJob job) async {
    state = BackgroundUpload(
      phase: UploadPhase.working,
      progress: 0.02,
      status: 'Preparing your reel…',
      thumbnail: job.thumbnail,
    );
    try {
      await job.run((progress, status) {
        if (!mounted || _job != job) return;
        state = state?.copyWith(progress: progress.clamp(0.0, 1.0), status: status);
      });
      if (!mounted || _job != job) return;
      state = state?.copyWith(phase: UploadPhase.done, progress: 1, status: 'Posted');
      _job = null;
      _hideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && state?.phase == UploadPhase.done) state = null;
      });
    } catch (e) {
      if (!mounted || _job != job) return;
      state = state?.copyWith(
        phase: UploadPhase.failed,
        status: "Couldn't post",
        error: PostsController.formatError(e),
      );
    }
  }

  /// Tries the failed post again.
  void retry() {
    final job = _job;
    if (job == null || isBusy) return;
    unawaited(_run(job));
  }

  /// Keeps the failed post in Drafts on this phone, so nothing is lost.
  Future<void> saveFailedAsDraft() async {
    final job = _job;
    if (job == null || isBusy) return;
    await LocalDraftsRepository.saveDraft(
      videoFile: job.video,
      thumbnailFile: job.thumbnail,
      caption: job.caption,
      duration: job.duration,
    );
    dismiss();
  }

  void dismiss() {
    _hideTimer?.cancel();
    _job = null;
    state = null;
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }
}

final backgroundUploadProvider =
    StateNotifierProvider<BackgroundUploadController, BackgroundUpload?>((ref) => BackgroundUploadController());
