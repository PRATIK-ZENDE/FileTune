import 'dart:convert';
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track_info.dart';

class TrackStorageService {
  static const String _tracksKey = 'tracks';
  final SharedPreferences _prefs;
  final _favoriteChangeController = StreamController<TrackInfo>.broadcast();

  Stream<TrackInfo> get onFavoriteChanged => _favoriteChangeController.stream;

  TrackStorageService(this._prefs);

  Future<void> saveTracks(List<TrackInfo> tracks) async {
    // Normal save: respect the TrackInfo values provided (including isFavorite).
    final tracksJson = tracks.map((track) => track.toJson()).toList();
    await _prefs.setString(_tracksKey, jsonEncode(tracksJson));
  }

  Future<void> saveTracksPreservingFavorites(List<TrackInfo> tracks) async {
    // Used by scan/refresh flows: they rebuild TrackInfo objects and often
    // default isFavorite=false. Preserve existing favorites by path.
    final existingByPath = <String, TrackInfo>{
      for (final t in loadTracks()) t.path: t,
    };

    final merged = tracks.map((track) {
      final prev = existingByPath[track.path];
      if (prev == null) return track;
      return track.copyWith(
        isFavorite: prev.isFavorite,
        artist: track.artist ?? prev.artist,
        albumArtPath: track.albumArtPath ?? prev.albumArtPath,
      );
    }).toList(growable: false);

    await saveTracks(merged);
  }

  List<TrackInfo> loadTracks() {
    final tracksJson = _prefs.getString(_tracksKey);
    if (tracksJson == null) return [];

    final List<dynamic> decoded = jsonDecode(tracksJson);
    return decoded.map((json) => TrackInfo.fromJson(json)).toList();
  }

  Future<void> toggleFavorite(TrackInfo track) async {
    final tracks = loadTracks();
    final index = tracks.indexWhere((t) => t.path == track.path);
    if (index != -1) {
      final updatedTrack = track.copyWith(isFavorite: !track.isFavorite);
      tracks[index] = updatedTrack;
      await saveTracks(tracks);
      _favoriteChangeController.add(updatedTrack);
    }
  }

  List<TrackInfo> getFavorites() {
    return loadTracks().where((track) => track.isFavorite).toList();
  }

  Future<void> clearTracks() async {
    await _prefs.remove(_tracksKey);
  }

  void dispose() {
    _favoriteChangeController.close();
  }
}
