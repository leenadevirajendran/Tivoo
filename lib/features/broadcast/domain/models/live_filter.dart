/// Filters a host can put on a live. The host picks one; the server stores it in
/// `live_rooms.active_filter` and every viewer's app applies the same one.
///
/// Keep the ids in step with `LIVE_FILTER_IDS` in
/// backend/app/modules/live_gateway/schemas.py.
enum LiveFilter {
  none('none', 'Normal'),
  warm('warm', 'Warm'),
  cool('cool', 'Cool'),
  vintage('vintage', 'Vintage'),
  mono('mono', 'B&W'),
  glow('glow', 'Glow'),
  soft('soft', 'Soft'),
  frameGold('frame_gold', 'Gold frame'),
  frameNeon('frame_neon', 'Neon frame');

  const LiveFilter(this.id, this.label);

  /// Value sent to and received from the backend.
  final String id;
  final String label;

  bool get isFrame => id.startsWith('frame_');

  /// The colour filters (no frames): the list the Post camera offers.
  static List<LiveFilter> get colorFilters => [for (final f in values) if (!f.isFrame) f];

  /// This filter's colour matrix, or null for [none] and the frames.
  List<double>? get matrix => _matrices[this];

  bool get hasColor => _matrices.containsKey(this);

  /// [matrix] mixed with no change by [strength] (0 = no change, 1 = full filter).
  List<double>? blendedMatrix(double strength) {
    final m = matrix;
    if (m == null) return null;
    final s = strength.clamp(0.0, 1.0);
    if (s <= 0.01) return null;
    return List<double>.generate(20, (i) => _identity[i] + (m[i] - _identity[i]) * s);
  }

  /// The filter for the Android effects engine: the 3x3 colour part row by row, then the
  /// three offsets scaled to 0..1. Null when there is no colour change.
  List<double>? engineMatrix(double strength) {
    final m = blendedMatrix(strength);
    if (m == null) return null;
    return [
      m[0], m[1], m[2], //
      m[5], m[6], m[7],
      m[10], m[11], m[12],
      m[4] / 255, m[9] / 255, m[14] / 255,
    ];
  }

  /// Unknown or missing ids fall back to [none], so a newer server never breaks an older app.
  static LiveFilter fromId(String? id) {
    for (final filter in LiveFilter.values) {
      if (filter.id == id) return filter;
    }
    return LiveFilter.none;
  }
}

const List<double> _identity = [
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0,
  0, 0, 1, 0, 0,
  0, 0, 0, 1, 0,
];

/// Colour matrices (Flutter's 4x5 layout, offsets in 0..255). One list for Live and the Post
/// camera: the effects engine draws them into the video, and the same numbers colour the
/// previews and the picker's sample circles.
const Map<LiveFilter, List<double>> _matrices = {
  LiveFilter.warm: [
    1.10, 0.04, 0.00, 0, 8, //
    0.02, 1.02, 0.00, 0, 4,
    0.00, 0.00, 0.88, 0, -4,
    0, 0, 0, 1, 0,
  ],
  LiveFilter.cool: [
    0.90, 0.00, 0.02, 0, -4, //
    0.00, 1.00, 0.04, 0, 0,
    0.02, 0.06, 1.12, 0, 10,
    0, 0, 0, 1, 0,
  ],
  LiveFilter.vintage: [
    0.62, 0.32, 0.10, 0, 14, //
    0.30, 0.56, 0.10, 0, 8,
    0.24, 0.26, 0.40, 0, 4,
    0, 0, 0, 1, 0,
  ],
  LiveFilter.mono: [
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ],
  LiveFilter.glow: [
    1.16, 0.00, 0.00, 0, 12, //
    0.00, 1.12, 0.00, 0, 12,
    0.00, 0.00, 1.10, 0, 14,
    0, 0, 0, 1, 0,
  ],
  // Soft beauty tone: lower contrast, a little lift and a gentle rosy warmth.
  LiveFilter.soft: [
    0.92, 0.04, 0.02, 0, 22, //
    0.02, 0.90, 0.02, 0, 16,
    0.02, 0.02, 0.88, 0, 18,
    0, 0, 0, 1, 0,
  ],
};
