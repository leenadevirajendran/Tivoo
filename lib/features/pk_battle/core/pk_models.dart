/// One gifter shown in the PK top-gifters row: name, photo URL (or bundled image) and points.
class PkGifter {
  final String name;
  final String avatar;
  final int total;

  const PkGifter({required this.name, required this.avatar, required this.total});
}
