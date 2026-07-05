class MusicFile {
  final String name;
  final String path;
  final String? artist;
  final String? title;
  final Duration? duration;
  final DateTime lastModified;

  MusicFile({
    required this.name,
    required this.path,
    this.artist,
    this.title,
    this.duration,
    DateTime? lastModified,
  }) : lastModified = lastModified ?? DateTime.now();

  String get displayName => title ?? name;
  String get displayArtist => artist ?? 'Unknown Artist';

  Uri get mediaUri {
    final value = path.trim();
    if (value.isEmpty) {
      return Uri();
    }
    // Supports MediaStore URIs like content://media/external/audio/media/123
    // and also file:// URIs if we ever store them.
    if (value.contains('://')) {
      return Uri.parse(value);
    }
    return Uri.file(value);
  }
}
