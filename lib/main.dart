import 'package:flutter/material.dart';
import 'dart:io';
import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'screens/music_list_screen.dart';
import 'screens/favorites_screen.dart';
import 'screens/search_screen.dart'; // Add this line
import 'screens/player_screen.dart';
import 'services/audio_player_service.dart';
import 'models/track_info.dart';
// import 'package:audio_service/audio_service.dart'; // Removed unused import

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isAndroid) {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    if (androidInfo.version.sdkInt >= 33) {
      await Permission.notification.request();
    }
  }

  // Initialize audio player service
  final audioService = AudioPlayerService();
  await audioService.initialize();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FileTune',
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFD4A055), // Gold accent
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF181818),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF181818),
          foregroundColor: Colors.white,
          elevation: 0,
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: Color(0xFF181818),
          selectedItemColor: Color(0xFFD4A055),
          unselectedItemColor: Colors.white70,
          showUnselectedLabels: true,
        ),
      ),
      home: const MainNavigation(),
    );
  }
}

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _currentIndex = 0;
  final List<Widget> _screens = const [
    MusicListScreen(),
    SearchScreen(), // Changed from _SearchScreen
    FavoritesScreen(),
  ];

  final _audioPlayer = AudioPlayerService().player;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _screens[_currentIndex],
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MiniPlayerBar(player: _audioPlayer),
          BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (index) => setState(() => _currentIndex = index),
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.explore),
                label: 'Explore',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.search),
                label: 'Search',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.star),
                label: 'Favourites',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class MiniPlayerBar extends StatelessWidget {
  final AudioPlayer player;

  const MiniPlayerBar({super.key, required this.player});

  String _titleFromMedia(MediaItem? media) {
    if (media == null) return 'Now Playing';
    if (media.title.isNotEmpty) return media.title;
    final path = media.id;
    final fileName = path.split(Platform.pathSeparator).last;
    return fileName;
  }

  List<TrackInfo> _tracksFromSequence(List<IndexedAudioSource> sequence) {
    final now = DateTime.now();
    return sequence
        .map((s) => s.tag as MediaItem?)
        .where((m) => m != null)
        .map((media) {
      final artUri = media!.artUri;
      return TrackInfo(
        path: media.id,
        name: media.title.isNotEmpty
            ? media.title
            : media.id.split(Platform.pathSeparator).last,
        artist: media.artist,
        duration: media.duration,
        lastModified: now,
        albumArtPath: artUri != null && artUri.scheme == 'file'
            ? artUri.toFilePath()
            : null,
        isFavorite: false,
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SequenceState?>(
      stream: player.sequenceStateStream,
      builder: (context, sequenceSnapshot) {
        final state = sequenceSnapshot.data;
        if (state == null || state.sequence.isEmpty) {
          return const SizedBox.shrink();
        }

        final currentIndex = state.currentIndex;
        final media = state.currentSource?.tag as MediaItem?;
        final title = _titleFromMedia(media);
        // duration is handled inside MiniPlayerSeekRow

        return Material(
          color: Theme.of(context).bottomNavigationBarTheme.backgroundColor ??
              Theme.of(context).colorScheme.surface,
          child: InkWell(
            onTap: () {
              final tracks = _tracksFromSequence(state.sequence);
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PlayerScreen(
                    tracks: tracks,
                    initialIndex: currentIndex,
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.skip_previous_rounded,
                            color: Colors.white),
                        onPressed: () async {
                          await player.seekToPrevious();
                        },
                      ),
                      StreamBuilder<PlayerState>(
                        stream: player.playerStateStream,
                        builder: (context, snapshot) {
                          final playing =
                              snapshot.data?.playing ?? player.playing;
                          return IconButton(
                            icon: Icon(
                              playing
                                  ? Icons.pause_circle_filled
                                  : Icons.play_circle_filled,
                              color: Theme.of(context).colorScheme.primary,
                              size: 34,
                            ),
                            onPressed: () async {
                              if (playing) {
                                await player.pause();
                              } else {
                                await player.play();
                              }
                            },
                          );
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.skip_next_rounded,
                            color: Colors.white),
                        onPressed: () async {
                          await player.seekToNext();
                        },
                      ),
                    ],
                  ),
                  MiniPlayerSeekRow(player: player),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class MiniPlayerSeekRow extends StatefulWidget {
  final AudioPlayer player;

  const MiniPlayerSeekRow({super.key, required this.player});

  @override
  State<MiniPlayerSeekRow> createState() => _MiniPlayerSeekRowState();
}

class _MiniPlayerSeekRowState extends State<MiniPlayerSeekRow> {
  bool _isDragging = false;
  double _dragProgress = 0.0;

  String _format(Duration d) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(d.inMinutes.remainder(60));
    final seconds = twoDigits(d.inSeconds.remainder(60));
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration?>(
      stream: widget.player.durationStream,
      builder: (context, durSnap) {
        final duration = durSnap.data ?? widget.player.duration;
        final canSeek = duration != null && duration.inMilliseconds > 0;

        return StreamBuilder<Duration>(
          stream: widget.player.positionStream,
          builder: (context, posSnap) {
            final position = posSnap.data ?? widget.player.position;
            final progress = !canSeek
                ? 0.0
                : (position.inMilliseconds / duration.inMilliseconds)
                    .clamp(0.0, 1.0);

            final shownProgress = _isDragging ? _dragProgress : progress;
            final shownPosition =
                !canSeek ? position : (duration * shownProgress);

            return Row(
              children: [
                Text(
                  _format(shownPosition),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 6),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 12),
                    ),
                    child: Slider(
                      value: shownProgress,
                      onChangeStart: canSeek
                          ? (v) => setState(() {
                                _isDragging = true;
                                _dragProgress = v;
                              })
                          : null,
                      onChanged: canSeek
                          ? (v) => setState(() {
                                _isDragging = true;
                                _dragProgress = v;
                              })
                          : null,
                      onChangeEnd: canSeek
                          ? (v) async {
                              final target = duration * v;
                              setState(() {
                                _isDragging = false;
                                _dragProgress = v;
                              });
                              await widget.player.seek(target);
                            }
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  duration == null ? '--:--' : _format(duration),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
