/// Parses a backend timestamp into device-local time.
///
/// The backend stores UTC but sends it without a zone (`2026-12-17T09:00:00`). Dart reads
/// zone-less strings as local time, which made new comments look hours old (or in the future).
DateTime? parseServerTime(Object? raw) {
  final parsed = DateTime.tryParse(raw?.toString() ?? '');
  if (parsed == null) return null;
  if (parsed.isUtc) return parsed.toLocal();
  return DateTime.utc(
    parsed.year,
    parsed.month,
    parsed.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
    parsed.millisecond,
    parsed.microsecond,
  ).toLocal();
}
