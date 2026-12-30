import 'dart:typed_data';

/// Editor changes the server bakes into the posted reel (see POST /api/videos):
/// trim, speed, the filter's colour matrix, and a PNG layer with the text and filter overlay.
class ReelEdits {
  /// Cut, in the original video's time. Null means "from the start" / "to the end".
  final int? trimStartMs;
  final int? trimEndMs;
  final double speed;

  /// Flutter ColorFilter.matrix values (20), or null for no filter.
  final List<double>? colorMatrix;

  /// Drawn for the editor's 9:16 frame; the server places it over the whole video.
  final Uint8List? overlayPng;

  const ReelEdits({
    this.trimStartMs,
    this.trimEndMs,
    this.speed = 1.0,
    this.colorMatrix,
    this.overlayPng,
  });

  /// Only sends a trim when the clip was really shortened (a few ms of slack).
  factory ReelEdits.from({
    required Duration duration,
    required Duration trimStart,
    required Duration trimEnd,
    double speed = 1.0,
    List<double>? colorMatrix,
    Uint8List? overlayPng,
  }) {
    const slack = 50;
    final start = trimStart.inMilliseconds;
    final end = trimEnd.inMilliseconds;
    final total = duration.inMilliseconds;
    return ReelEdits(
      trimStartMs: start > slack ? start : null,
      trimEndMs: (end > 0 && (total <= 0 || end < total - slack)) ? end : null,
      speed: speed,
      colorMatrix: colorMatrix,
      overlayPng: overlayPng,
    );
  }

  bool get isEmpty =>
      trimStartMs == null &&
      trimEndMs == null &&
      (speed - 1.0).abs() < 0.01 &&
      colorMatrix == null &&
      (overlayPng == null || overlayPng!.isEmpty);

  /// The form fields for the upload. The PNG goes as the `overlay` file.
  Map<String, String> toFields() => {
        if (trimStartMs != null) 'trim_start_ms': '$trimStartMs',
        if (trimEndMs != null) 'trim_end_ms': '$trimEndMs',
        if ((speed - 1.0).abs() >= 0.01) 'speed': speed.toStringAsFixed(2),
        if (colorMatrix != null && colorMatrix!.length == 20)
          'color_matrix': '[${colorMatrix!.map((v) => _num(v)).join(',')}]',
      };

  static String _num(double v) {
    final s = v.toStringAsFixed(4);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }
}
