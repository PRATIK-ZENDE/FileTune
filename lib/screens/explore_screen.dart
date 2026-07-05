import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import '../models/track_info.dart';
import '../services/audio_player_service.dart';
import '../services/track_storage_service.dart';
import '../models/music_file_scanner.dart';
import '../screens/player_screen.dart';

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen>
    with SingleTickerProviderStateMixin {
  final _audioPlayer = AudioPlayerService().player;
  bool _hasLoadedTracks = false;
  late TrackStorageService _storageService;
  List<TrackInfo> _tracks = [];
  TrackInfo? _currentTrack;
  bool _isPlaying = false;
  bool _isLoading = true;
  late AnimationController _rotationController;
  late Animation<double> _rotationAnimation;

  @override
  void initState() {
    super.initState();
    _initializeServices();
    _setupAudioPlayer();
    _setupAnimations();
  }

  void _setupAnimations() {
    _rotationController = AnimationController(
      duration: const Duration(seconds: 20),
      vsync: this,
    );
    _rotationAnimation =
        Tween<double>(begin: 0, end: 2).animate(_rotationController);
    _rotationController.repeat();
  }

  Future<void> _initializeServices() async {
    final prefs = await SharedPreferences.getInstance();
    _storageService = TrackStorageService(prefs);
    if (!_hasLoadedTracks) {
      await _loadTracks();
    }
  }

  void _setupAudioPlayer() {
    _audioPlayer.playerStateStream.listen((state) {
      if (mounted) {
        setState(() {
          _isPlaying = state.playing;
          if (state.playing) {
            _rotationController.repeat();
          } else {
            _rotationController.stop();
          }
        });
      }
    });

    _audioPlayer.currentIndexStream.listen((index) {
      if (!mounted) return;
      if (index == null) return;
      if (index < 0 || index >= _tracks.length) return;
      setState(() {
        _currentTrack = _tracks[index];
      });
    });
  }

  Future<void> _loadTracks({bool forceScan = false}) async {
    List<TrackInfo> trackList = [];
    if (!forceScan) {
      trackList = _storageService.loadTracks();
    }
    // Only show loading if we actually need to scan or load from cache
    if (trackList.isEmpty || forceScan) {
      setState(() {
        _isLoading = true;
      });
    }
    try {
      if (trackList.isEmpty || forceScan) {
        final scanner = await MusicFileScanner.create();
        final musicFiles = await scanner.scan();
        trackList = musicFiles
            .map((file) => TrackInfo(
                  path: file.path,
                  name: file.name,
                  duration: file.duration,
                  lastModified: file.lastModified,
                ))
            .toList();
        await _storageService.saveTracksPreservingFavorites(trackList);
      }
      setState(() {
        _tracks = trackList;
        _hasLoadedTracks = true;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading tracks: $e')),
        );
      }
    }
  }

  Future<void> _playTrack(TrackInfo track) async {
    try {
      final index = _tracks.indexWhere((t) => t.path == track.path);
      if (index < 0) return;

      if (_currentTrack?.path == track.path) {
        if (_isPlaying) {
          await _audioPlayer.pause();
        } else {
          await _audioPlayer.play();
        }
      } else {
        final playlist = ConcatenatingAudioSource(
          useLazyPreparation: true,
          children: _tracks.map((t) {
            final item = MediaItem(
              id: t.path,
              title: t.displayName,
              artist: t.displayArtist,
            );
            return AudioSource.uri(t.mediaUri, tag: item);
          }).toList(growable: false),
        );

        await _audioPlayer.setAudioSource(playlist, initialIndex: index);
        await _audioPlayer.play();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error playing track: $e')),
        );
      }
    }
  }

  Future<void> _skipToNext() async {
    try {
      await _audioPlayer.seekToNext();
    } catch (_) {
      // Ignore when no next item.
    }
  }

  Future<void> _skipToPrevious() async {
    try {
      await _audioPlayer.seekToPrevious();
    } catch (_) {
      // Ignore when no previous item.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _tracks.length,
                    itemBuilder: (context, index) {
                      final track = _tracks[index];
                      final isPlaying =
                          _currentTrack?.path == track.path && _isPlaying;
                      return ListTile(
                        leading: GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PlayerScreen(
                                  tracks: _tracks,
                                  initialIndex: index,
                                ),
                              ),
                            );
                          },
                          child: CircleAvatar(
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
                        ),
                        title: Text(track.displayName),
                        subtitle: Text(track.displayArtist),
                        trailing: IconButton(
                          icon: Icon(
                            isPlaying ? Icons.pause : Icons.play_arrow,
                            color: isPlaying
                                ? Theme.of(context).colorScheme.primary
                                : Colors.white,
                          ),
                          onPressed: () => _playTrack(track),
                        ),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PlayerScreen(
                                tracks: _tracks,
                                initialIndex: index,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                if (_currentTrack != null)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 10,
                          offset: const Offset(0, -5),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedBuilder(
                          animation: _rotationAnimation,
                          builder: (context, child) {
                            return Transform.rotate(
                              angle: _rotationAnimation.value * 3.14159,
                              child: Container(
                                width: 200,
                                height: 200,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.1),
                                  image: _currentTrack?.albumArtPath != null
                                      ? DecorationImage(
                                          image: FileImage(File(
                                              _currentTrack!.albumArtPath!)),
                                          fit: BoxFit.cover,
                                        )
                                      : null,
                                ),
                                child: _currentTrack?.albumArtPath == null
                                    ? Icon(
                                        Icons.music_note,
                                        size: 80,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      )
                                    : null,
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _currentTrack!.displayName,
                          style: Theme.of(context).textTheme.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                        Text(
                          _currentTrack!.displayArtist,
                          style: Theme.of(context).textTheme.bodyLarge,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.skip_previous, size: 40),
                              onPressed: _skipToPrevious,
                            ),
                            IconButton(
                              icon: Icon(
                                _isPlaying
                                    ? Icons.pause_circle_filled
                                    : Icons.play_circle_filled,
                                size: 64,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              onPressed: () => _playTrack(_currentTrack!),
                            ),
                            IconButton(
                              icon: const Icon(Icons.skip_next, size: 40),
                              onPressed: _skipToNext,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: () async {
                    setState(() {
                      _isLoading = true;
                      _hasLoadedTracks = false;
                    });
                    await _loadTracks(forceScan: true);
                  },
                ),
              ],
            ),
    );
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    _rotationController.dispose();
    super.dispose();
  }
}
