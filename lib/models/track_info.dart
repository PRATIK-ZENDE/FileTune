class TrackInfo {
  final String path;
  final String name;
  final String? artist;
  final Duration? duration;
  final DateTime lastModified;
  final String? albumArtPath;
  final bool isFavorite;

  TrackInfo({
    required this.path,
    required this.name,
    this.artist,
    this.duration,
    required this.lastModified,
    this.albumArtPath,
    this.isFavorite = false,
  });

  Map<String, dynamic> toJson() {
    return {
      'path': path,
      'name': name,
      'artist': artist,
      'duration': duration?.inMilliseconds,
      'lastModified': lastModified.toIso8601String(),
      'albumArtPath': albumArtPath,
      'isFavorite': isFavorite,
    };
  }

  factory TrackInfo.fromJson(Map<String, dynamic> json) {
    return TrackInfo(
      path: json['path'],
      name: json['name'],
      artist: json['artist'],
      duration: json['duration'] != null
          ? Duration(milliseconds: json['duration'])
          : null,
      lastModified: DateTime.parse(json['lastModified']),
      albumArtPath: json['albumArtPath'],
      isFavorite: json['isFavorite'] ?? false,
    );
  }

  String get displayName {
    final nameWithoutExtension =
        name.replaceAll(RegExp(r'\.(mp3|wav|m4a|aac|ogg)$'), '');
    return nameWithoutExtension;
  }

  String get displayArtist {
    return artist ?? 'Unknown Artist';
  }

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

  TrackInfo copyWith({
    String? path,
    String? name,
    String? artist,
    Duration? duration,
    DateTime? lastModified,
    String? albumArtPath,
    bool? isFavorite,
  }) {
    return TrackInfo(
      path: path ?? this.path,
      name: name ?? this.name,
      artist: artist ?? this.artist,
      duration: duration ?? this.duration,
      lastModified: lastModified ?? this.lastModified,
      albumArtPath: albumArtPath ?? this.albumArtPath,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }
}
