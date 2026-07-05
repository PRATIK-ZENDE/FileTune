import 'package:flutter/material.dart';
import '../models/music_file.dart';
import '../models/music_file_scanner.dart';
import '../utils/duration_formatter.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';
import 'player_screen.dart';
import '../models/track_info.dart';
import '../services/audio_player_service.dart';
import '../services/track_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';

class MusicListScreen extends StatefulWidget {
  const MusicListScreen({super.key});

  @override
  State<MusicListScreen> createState() => _MusicListScreenState();
}

class _MusicListScreenState extends State<MusicListScreen> {
  List<MusicFile> _musicFiles = [];
  bool _isLoading = true;
  String? _currentlyPlaying;
  bool _isPlaying = false;
  SortBy _currentSort = SortBy.name;
  late MusicFileScanner _scanner;
  final List<String> _scanDirectories = [];
  bool _hasLoadedMusic = false;
  late TrackStorageService _storageService;
  bool _storageReady = false;
  bool _scannerReady = false;

  StreamSubscription<TrackInfo>? _favoriteSubscription;
  StreamSubscription<int?>? _currentIndexSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;

  @override
  void initState() {
    super.initState();
    _setupAudioPlayer();
    _initStorageService();
    _initializeScanner();
  }

  void _setupAudioPlayer() {
    final audioPlayer = AudioPlayerService().player;

    _currentIndexSubscription = audioPlayer.currentIndexStream.listen((index) {
      if (!mounted) return;
      if (index != null && index >= 0 && index < _musicFiles.length) {
        setState(() => _currentlyPlaying = _musicFiles[index].path);
      } else {
        setState(() => _currentlyPlaying = null);
      }
    });

    _playerStateSubscription = audioPlayer.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() => _isPlaying = state.playing);
    });
  }

  Future<void> _initializeScanner() async {
    try {
      _scanner = await MusicFileScanner.create();
      _scannerReady = true;

      _scanDirectories
        ..clear()
        ..addAll(_scanner.directories);

      _maybeLoadMusicFiles();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error initializing scanner: $e')),
      );
    }
  }

  Future<void> _initStorageService() async {
    final prefs = await SharedPreferences.getInstance();
    _storageService = TrackStorageService(prefs);
    _storageReady = true;

    _favoriteSubscription = _storageService.onFavoriteChanged.listen((track) {
      final index = _musicFiles.indexWhere((file) => file.path == track.path);
      if (index != -1 && mounted) {
        setState(() {
          _musicFiles[index] = MusicFile(
            path: track.path,
            name: track.name,
            artist: track.artist,
            duration: track.duration,
            lastModified: track.lastModified,
          );
        });
      }
    });

    _maybeLoadMusicFiles();
  }

  void _maybeLoadMusicFiles() {
    if (!_storageReady || !_scannerReady) return;
    if (_hasLoadedMusic) return;
    _loadMusicFiles();
  }

  Future<void> _loadMusicFiles({bool forceScan = false}) async {
    if (!_storageReady || !_scannerReady) return;

    List<TrackInfo> trackList = [];
    if (!forceScan) {
      trackList = _storageService.loadTracks();
    }

    if (trackList.isEmpty || forceScan) {
      setState(() {
        _isLoading = true;
      });
    }

    try {
      if (trackList.isEmpty || forceScan) {
        final files = await _scanner.scan(sortBy: _currentSort);
        trackList = files
            .map((music) => TrackInfo(
                  path: music.path,
                  name: music.name,
                  artist: music.artist,
                  duration: music.duration,
                  lastModified: music.lastModified,
                  albumArtPath: null,
                ))
            .toList();
        await _storageService.saveTracksPreservingFavorites(trackList);
      }

      setState(() {
        _musicFiles = trackList
            .map((t) => MusicFile(
                  name: t.name,
                  path: t.path,
                  artist: t.artist,
                  duration: t.duration,
                  lastModified: t.lastModified,
                ))
            .toList();
        _hasLoadedMusic = true;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  Future<void> _handleRefresh() async {
    setState(() {
      _isLoading = true;
      _hasLoadedMusic = false;
    });
    await _loadMusicFiles(forceScan: true);
  }

  void _changeSortOrder(SortBy newSort) {
    setState(() {
      _currentSort = newSort;
      _hasLoadedMusic = false;
    });
    _loadMusicFiles(forceScan: true);
  }

  void _navigateToPlayer(int index) {
    final trackList = _musicFiles
        .map((music) => TrackInfo(
              path: music.path,
              name: music.name,
              artist: music.artist,
              duration: music.duration,
              lastModified: music.lastModified,
              albumArtPath: null,
              isFavorite: _storageService
                  .getFavorites()
                  .any((fav) => fav.path == music.path),
            ))
        .toList();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          tracks: trackList,
          initialIndex: index,
        ),
      ),
    ).then((_) => _loadMusicFiles()); // Reload to refresh favorite status
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Music Files'),
        actions: [
          PopupMenuButton<SortBy>(
            icon: const Icon(Icons.sort),
            onSelected: _changeSortOrder,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: SortBy.name,
                child: Text('Sort by name'),
              ),
              const PopupMenuItem(
                value: SortBy.lastModified,
                child: Text('Sort by date'),
              ),
              const PopupMenuItem(
                value: SortBy.duration,
                child: Text('Sort by duration'),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _handleRefresh,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Scanning music files...'),
                ],
              ),
            )
          : _musicFiles.isEmpty
              ? RefreshIndicator(
                  onRefresh: _handleRefresh,
                  child: ListView(
                    children: const [
                      SizedBox(height: 200),
                      Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.music_off, size: 48, color: Colors.grey),
                            SizedBox(height: 16),
                            Text('No music files found'),
                            Text(
                              'Pull down to refresh',
                              style: TextStyle(
                                color: Colors.grey,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _handleRefresh,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _musicFiles.length,
                    itemBuilder: (context, index) {
                      final music = _musicFiles[index];
                      final isPlaying =
                          _currentlyPlaying == music.path && _isPlaying;
                      final isFavorite = _storageService
                          .getFavorites()
                          .any((fav) => fav.path == music.path);

                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeInOut,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: isPlaying
                              ? Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.15)
                              : Colors.white10,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            if (isPlaying)
                              BoxShadow(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.2),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                          ],
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          onTap: () => _navigateToPlayer(index),
                          leading: GestureDetector(
                            onTap: () => _navigateToPlayer(index),
                            child: CircleAvatar(
                              radius: 28,
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.2),
                              child: Icon(
                                isPlaying ? Icons.music_note : Icons.audiotrack,
                                color: isPlaying
                                    ? Theme.of(context).colorScheme.primary
                                    : Colors.white,
                                size: 28,
                              ),
                            ),
                          ),
                          title: Text(
                            music.displayName,
                            style: TextStyle(
                              fontWeight: isPlaying
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: Colors.white,
                            ),
                          ),
                          subtitle: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  music.displayArtist,
                                  style: const TextStyle(color: Colors.white70),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (music.duration != null) ...[
                                const Text(' • ',
                                    style: TextStyle(color: Colors.white38)),
                                Text(
                                  DurationFormatter.format(music.duration),
                                  style:
                                      const TextStyle(color: Color(0xFFD4A055)),
                                ),
                              ],
                              if (isFavorite) ...[
                                const Text(' • ',
                                    style: TextStyle(color: Colors.white38)),
                                const Icon(Icons.star,
                                    color: Color(0xFFD4A055), size: 16),
                              ],
                            ],
                          ),
                          trailing: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            transitionBuilder: (child, anim) =>
                                ScaleTransition(scale: anim, child: child),
                            child: IconButton(
                              key: ValueKey(isPlaying),
                              icon: Icon(
                                isPlaying
                                    ? Icons.pause_circle_filled
                                    : Icons.play_circle_fill,
                                color: isPlaying
                                    ? Theme.of(context).colorScheme.primary
                                    : Colors.white,
                                size: 36,
                              ),
                              onPressed: () async {
                                final trackList = _musicFiles
                                    .map((music) => TrackInfo(
                                          path: music.path,
                                          name: music.name,
                                          artist: music.artist,
                                          duration: music.duration,
                                          lastModified: music.lastModified,
                                          albumArtPath: null,
                                        ))
                                    .toList();
                                final audioPlayer = AudioPlayerService().player;

                                final currentSequence = audioPlayer.sequence;
                                final isCurrent = audioPlayer.currentIndex ==
                                        index &&
                                    currentSequence != null &&
                                    currentSequence.length ==
                                        trackList.length &&
                                    List.generate(trackList.length, (i) {
                                      final media =
                                          currentSequence[i].tag as MediaItem?;
                                      return media?.id == trackList[i].path;
                                    }).every((b) => b);

                                if (isCurrent) {
                                  if (audioPlayer.playing) {
                                    await audioPlayer.pause();
                                  } else {
                                    await audioPlayer.play();
                                  }
                                } else {
                                  final playlist = ConcatenatingAudioSource(
                                    children: trackList.map((track) {
                                      final item = MediaItem(
                                        id: track.path,
                                        title: track.displayName,
                                        artist:
                                            track.artist ?? 'Unknown Artist',
                                        duration: track.duration,
                                        artUri: track.albumArtPath != null
                                            ? Uri.file(track.albumArtPath!)
                                            : null,
                                      );
                                      return AudioSource.uri(track.mediaUri,
                                          tag: item);
                                    }).toList(),
                                  );
                                  try {
                                    await audioPlayer.stop();
                                    await audioPlayer.setAudioSource(
                                      playlist,
                                      initialIndex: index,
                                      initialPosition: Duration.zero,
                                    );
                                    await audioPlayer.seek(Duration.zero,
                                        index: index);
                                    await audioPlayer.play();
                                  } catch (e) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content:
                                              Text('Error playing file: $e')),
                                    );
                                  }
                                }
                              },
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
    );
  }

  @override
  void dispose() {
    _favoriteSubscription?.cancel();
    _currentIndexSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _storageService.dispose();
    super.dispose();
  }
}
