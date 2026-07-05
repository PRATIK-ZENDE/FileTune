import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'music_file.dart';

enum SortBy { name, lastModified, duration }

class MusicFileScanner {
  final List<String> directories;
  final List<String> supportedFormats;
  final OnAudioQuery _audioQuery;

  MusicFileScanner({
    required this.directories,
    List<String>? supportedFormats,
  })  : supportedFormats =
            supportedFormats ?? ['mp3', 'wav', 'm4a', 'aac', 'ogg'],
        _audioQuery = OnAudioQuery();

  static Future<MusicFileScanner> create() async {
    final dirs = <String>[];
    try {
      if (Platform.isAndroid) {
        // MediaStore will be used on Android; directories are kept only as a
        // fallback for older devices / edge cases.
        // Prefer common music locations first (much faster than scanning the
        // entire storage root).
        const candidates = <String>[
          '/storage/emulated/0/Music',
          '/storage/emulated/0/Download',
          '/storage/emulated/0/Audio',
          '/storage/emulated/0/Ringtones',
          '/storage/emulated/0/Notifications',
        ];

        for (final c in candidates) {
          final d = Directory(c);
          if (await d.exists()) {
            dirs.add(c);
          }
        }

        // Fallback to storage root if none of the above exist.
        if (dirs.isEmpty) {
          dirs.add('/storage/emulated/0');
        }
      }
    } catch (e) {
      throw Exception('Failed to initialize directories: $e');
    }
    return MusicFileScanner(directories: dirs);
  }

  // Add a new directory to scan
  void addDirectory(String directory) {
    if (!directories.contains(directory)) {
      directories.add(directory);
    }
  }

  // Remove a directory from scanning
  void removeDirectory(String directory) {
    directories.remove(directory);
  }

  Future<int> _getAndroidSdkVersion() async {
    try {
      final androidInfo = await DeviceInfoPlugin().androidInfo;
      return androidInfo.version.sdkInt;
    } catch (e) {
      return 0;
    }
  }

  Future<bool> _checkPermissions() async {
    if (Platform.isAndroid) {
      try {
        // Check if we're running on Android 13 or higher
        final sdkInt = await _getAndroidSdkVersion();
        if (sdkInt >= 33) {
          // For Android 13+, we need READ_MEDIA_AUDIO permission
          final audioPermission = await Permission.audio.status;
          if (!audioPermission.isGranted) {
            final result = await Permission.audio.request();
            if (!result.isGranted) {
              if (await Permission.audio.isPermanentlyDenied) {
                await openAppSettings();
              }
              return false;
            }
          }
          return true;
        }

        // Android 12 and below: storage permission.
        final storage = await Permission.storage.status;
        if (!storage.isGranted) {
          final result = await Permission.storage.request();
          if (!result.isGranted) {
            if (await Permission.storage.isPermanentlyDenied) {
              await openAppSettings();
            }
            return false;
          }
        }

        return true;
      } catch (e) {
        return false;
      }
    }
    return true; // For non-Android platforms
  }

  Future<List<MusicFile>> scan({SortBy sortBy = SortBy.name}) async {
    if (Platform.isAndroid) {
      return _scanWithMediaStore(sortBy: sortBy);
    }

    if (!await _checkPermissions()) {
      throw Exception('Storage permission denied');
    }

    List<MusicFile> musicFiles = [];
    for (final directory in directories) {
      // Skip Android/data directory
      if (directory.contains('Android/data')) {
        continue;
      }
      final dir = Directory(directory);
      if (!await dir.exists()) {
        continue;
      }
      try {
        await for (final entity
            in dir.list(recursive: true).handleError((error) {
          return const Stream.empty();
        })) {
          // Skip Android/data directories
          if (entity.path.contains('Android/data')) {
            continue;
          }
          if (entity is File) {
            String extension = path.extension(entity.path).toLowerCase();
            if (extension.isNotEmpty) {
              extension = extension.substring(1);
              if (supportedFormats.contains(extension)) {
                final musicFile = await _processMusicFile(entity);
                if (musicFile != null) {
                  musicFiles.add(musicFile);
                }
              }
            }
          }
        }
      } catch (e) {
        continue;
      }
    }
    // Sort the music files based on the specified criteria
    switch (sortBy) {
      case SortBy.name:
        musicFiles.sort((a, b) => a.displayName.compareTo(b.displayName));
      case SortBy.lastModified:
        musicFiles.sort((a, b) => b.lastModified.compareTo(a.lastModified));
      case SortBy.duration:
        musicFiles.sort((a, b) {
          if (a.duration == null) return 1;
          if (b.duration == null) return -1;
          return a.duration!.compareTo(b.duration!);
        });
    }
    return musicFiles;
  }

  Future<List<MusicFile>> _scanWithMediaStore({required SortBy sortBy}) async {
    // on_audio_query handles the correct MediaStore permissions for most cases.
    // If permission is denied, we fall back to our existing permission flow.
    try {
      final hasPermission = await _audioQuery.permissionsStatus();
      if (!hasPermission) {
        final granted = await _audioQuery.permissionsRequest();
        if (!granted) {
          // Fall back to permission_handler message.
          if (!await _checkPermissions()) {
            throw Exception('Storage permission denied');
          }
        }
      }
    } catch (_) {
      if (!await _checkPermissions()) {
        throw Exception('Storage permission denied');
      }
    }

    final sortType = switch (sortBy) {
      SortBy.name => SongSortType.TITLE,
      SortBy.lastModified => SongSortType.DATE_ADDED,
      SortBy.duration => SongSortType.DURATION,
    };

    final songs = await _audioQuery.querySongs(
      sortType: sortType,
      orderType: OrderType.ASC_OR_SMALLER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );

    // Map SongModel -> MusicFile. Use content Uri so playback works even if
    // the physical file path is inaccessible under scoped storage.
    final results = <MusicFile>[];
    for (final s in songs) {
      final uriString = s.uri;
      if (uriString == null || uriString.isEmpty) continue;

      final display = s.displayNameWOExt.trim();
      final title = s.title.trim();
      final name =
          display.isNotEmpty ? display : (title.isNotEmpty ? title : 'Unknown');

      results.add(
        MusicFile(
          name: name,
          path: uriString,
          artist: s.artist,
          title: s.title,
          duration:
              s.duration != null ? Duration(milliseconds: s.duration!) : null,
          lastModified: s.dateAdded != null
              ? DateTime.fromMillisecondsSinceEpoch(s.dateAdded! * 1000)
              : DateTime.now(),
        ),
      );
    }

    return results;
  }

  Future<MusicFile?> _processMusicFile(File file) async {
    try {
      return MusicFile(
        name: path.basename(file.path),
        path: file.path,
        // Duration probing via an AudioPlayer per file is extremely expensive.
        // We let duration populate naturally when the track is actually played.
        lastModified: await file.lastModified(),
      );
    } catch (e) {
      return MusicFile(
        name: path.basename(file.path),
        path: file.path,
        lastModified: await file.lastModified(),
      );
    }
  }
}
