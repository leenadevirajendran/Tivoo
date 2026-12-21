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

  /// Unknown or missing ids fall back to [none], so a newer server never breaks an older app.
  static LiveFilter fromId(String? id) {
    for (final filter in LiveFilter.values) {
      if (filter.id == id) return filter;
    }
    return LiveFilter.none;
  }
}
