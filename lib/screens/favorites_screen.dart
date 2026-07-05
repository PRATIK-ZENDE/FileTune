import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track_info.dart';
import '../services/track_storage_service.dart';
import '../services/audio_player_service.dart';
import 'player_screen.dart';
import 'package:just_audio/just_audio.dart';
import 'dart:async';
import 'package:audio_service/audio_service.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  late TrackStorageService _storageService;
  List<TrackInfo> _favoriteTracks = [];
  bool _isLoading = true;
  final _audioPlayer = AudioPlayerService().player;
  String? _currentlyPlaying;
  bool _isPlaying = false;
  StreamSubscription<TrackInfo>? _favoriteSubscription;
  StreamSubscription<SequenceState?>? _sequenceSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;

  @override
  void initState() {
    super.initState();
    _initializeStorageService();
    _setupAudioPlayer();
  }

  void _setupAudioPlayer() {
    _sequenceSubscription = _audioPlayer.sequenceStateStream.listen((state) {
      if (state == null) return;
      if (!mounted) return;
      final media = state.currentSource?.tag as MediaItem?;
      setState(() {
        _currentlyPlaying = media?.id;
      });
    });

    _playerStateSubscription = _audioPlayer.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state.playing;
      });
    });
  }

  Future<void> _initializeStorageService() async {
    final prefs = await SharedPreferences.getInstance();
    _storageService = TrackStorageService(prefs);
    _favoriteSubscription = _storageService.onFavoriteChanged.listen((track) {
      _loadFavorites(); // Reload the entire favorites list when changes occur
    });
    _loadFavorites();
  }

  void _loadFavorites() {
    setState(() {
      _isLoading = true;
    });

    _favoriteTracks = _storageService.getFavorites();

    setState(() {
      _isLoading = false;
    });
  }

  Future<void> _playTrack(int index) async {
    if (_currentlyPlaying == _favoriteTracks[index].path) {
      if (_isPlaying) {
        await _audioPlayer.pause();
      } else {
        await _audioPlayer.play();
      }
      return;
    }

    final playlist = ConcatenatingAudioSource(
      children: _favoriteTracks.map((track) {
        final item = MediaItem(
          id: track.path,
          title: track.displayName,
          artist: track.artist ?? 'Unknown Artist',
          duration: track.duration,
          artUri:
              track.albumArtPath != null ? Uri.file(track.albumArtPath!) : null,
        );
        return AudioSource.uri(track.mediaUri, tag: item);
      }).toList(),
    );

    try {
      await _audioPlayer.stop();
      await _audioPlayer.setAudioSource(
        playlist,
        initialIndex: index,
        initialPosition: Duration.zero,
      );
      await _audioPlayer.seek(Duration.zero, index: index);
      await _audioPlayer.play();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error playing track: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _favoriteSubscription?.cancel();
    _sequenceSubscription?.cancel();
    _playerStateSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Favorites'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadFavorites,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _favoriteTracks.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.star_border, size: 64, color: Colors.grey),
                      SizedBox(height: 16),
                      Text(
                        'No favorite tracks yet',
                        style: TextStyle(color: Colors.white70),
                      ),
                      Text(
                        'Add songs to favorites by tapping the star icon',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _favoriteTracks.length,
                  itemBuilder: (context, index) {
                    final track = _favoriteTracks[index];
                    final isPlaying =
                        _currentlyPlaying == track.path && _isPlaying;

                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.2),
                        child: Icon(
                          isPlaying ? Icons.music_note : Icons.audiotrack,
                          color: isPlaying
                              ? Theme.of(context).colorScheme.primary
                              : Colors.white,
                        ),
                      ),
                      title: Text(
                        track.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight:
                              isPlaying ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      subtitle: Text(
                        track.displayArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      trailing: IconButton(
                        icon: Icon(
                          isPlaying
                              ? Icons.pause_circle_filled
                              : Icons.play_circle_fill,
                          color: isPlaying
                              ? Theme.of(context).colorScheme.primary
                              : Colors.white,
                          size: 36,
                        ),
                        onPressed: () => _playTrack(index),
                      ),
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PlayerScreen(
                              tracks: _favoriteTracks,
                              initialIndex: index,
                            ),
                          ),
                        ).then((_) =>
                            _loadFavorites()); // Refresh list when returning
                      },
                    );
                  },
                ),
    );
  }
}
