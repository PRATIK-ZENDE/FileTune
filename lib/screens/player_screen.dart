import 'package:flutter/material.dart';
import 'dart:math';
import 'dart:async';
import 'package:just_audio/just_audio.dart';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track_info.dart';
import '../services/audio_player_service.dart';
import '../services/track_storage_service.dart';
import 'package:audio_service/audio_service.dart';

class PlayerScreen extends StatefulWidget {
  final List<TrackInfo> tracks;
  final int initialIndex;
  final VoidCallback? onBack;

  const PlayerScreen({
    super.key,
    required this.tracks,
    required this.initialIndex,
    this.onBack,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late ConcatenatingAudioSource _playlist;
  int _currentIndex = 0;
  Duration _current = Duration.zero;
  Duration _total = const Duration(seconds: 1);
  bool _isPlaying = false;
  bool _isShuffle = false;
  bool _isRepeat = false;
  bool _isSeeking = false;
  late TrackStorageService _storageService;

  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<int?>? _currentIndexSubscription;

  final _audioPlayer = AudioPlayerService().player;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _initializeStorageService();
    _maybeSetPlaylist();
    _setupAudioPlayer();
  }

  Future<void> _initializeStorageService() async {
    final prefs = await SharedPreferences.getInstance();
    _storageService = TrackStorageService(prefs);
  }

  void _setupAudioPlayer() {
    _positionSubscription = _audioPlayer.positionStream.listen((pos) {
      if (!_isSeeking && mounted) {
        setState(() => _current = pos);
      }
    });
    _durationSubscription = _audioPlayer.durationStream.listen((dur) {
      if (dur != null && mounted) {
        setState(() => _total = dur);
      }
    });
    _playerStateSubscription = _audioPlayer.playerStateStream.listen((state) {
      if (mounted) {
        setState(() => _isPlaying = state.playing);
      }
    });
    _currentIndexSubscription = _audioPlayer.currentIndexStream.listen((idx) {
      if (idx != null && idx != _currentIndex && mounted) {
        final duration = _audioPlayer.duration;
        setState(() {
          _currentIndex = idx;
          _current = Duration.zero;
          if (duration != null) {
            _total = duration;
          }
        });
      }
    });
  }

  Future<void> _maybeSetPlaylist() async {
    // Check if the current playlist matches the requested one
    final requestedPaths = widget.tracks.map((t) => t.path).toList();
    final currentSequence = _audioPlayer.sequence;
    final currentPaths = currentSequence == null
        ? <String?>[]
        : currentSequence.map((s) => (s.tag as MediaItem?)?.id).toList();
    bool samePlaylist = false;
    bool sameIndex = _audioPlayer.currentIndex == widget.initialIndex;

    if (currentPaths.isNotEmpty) {
      samePlaylist = currentPaths.length == requestedPaths.length &&
          List.generate(currentPaths.length,
              (i) => currentPaths[i] == requestedPaths[i]).every((b) => b);
    }

    if (!samePlaylist || !sameIndex) {
      _playlist = ConcatenatingAudioSource(
        children: widget.tracks.map((track) {
          final item = MediaItem(
            id: track.path,
            title: track.displayName,
            artist: track.artist ?? 'Unknown Artist',
            duration: track.duration,
            artUri: track.albumArtPath != null
                ? Uri.file(track.albumArtPath!)
                : null,
          );
          return AudioSource.uri(track.mediaUri, tag: item);
        }).toList(),
      );
      try {
        await _audioPlayer.stop();
        await _audioPlayer.setAudioSource(
          _playlist,
          initialIndex: widget.initialIndex,
          initialPosition: Duration.zero,
        );
        await _audioPlayer.seek(Duration.zero, index: widget.initialIndex);
        await _audioPlayer.play();
        setState(() {
          _current = Duration.zero;
          _total = _audioPlayer.duration ?? _total;
        });
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error loading audio: $e')),
          );
        }
      }
    } else {
      // Same playlist, update position display for current song
      setState(() {
        _current = _audioPlayer.position;
        _total = _audioPlayer.duration ?? _total;
      });
    }
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _currentIndexSubscription?.cancel();
    _storageService.dispose();
    super.dispose();
  }

  void _onSeek(double value) async {
    final newPosition = _total * value;
    setState(() {
      _isSeeking = false;
      _current = newPosition;
    });
    await _audioPlayer.seek(newPosition);
  }

  Future<void> _toggleFavorite() async {
    final currentTrack = widget.tracks[_currentIndex];
    // Toggle favorite state immediately in UI
    setState(() {
      widget.tracks[_currentIndex] =
          currentTrack.copyWith(isFavorite: !currentTrack.isFavorite);
    });

    try {
      await _storageService.toggleFavorite(currentTrack);
      final message = !currentTrack.isFavorite
          ? 'Added to favorites'
          : 'Removed from favorites';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      // Revert UI state if operation failed
      if (mounted) {
        setState(() {
          widget.tracks[_currentIndex] = currentTrack;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to update favorites'),
            duration: Duration(seconds: 1),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.tracks[_currentIndex];
    final progress = _total.inMilliseconds == 0
        ? 0.0
        : _current.inMilliseconds / _total.inMilliseconds;
    return Scaffold(
      backgroundColor: const Color(0xFF181818),
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new_rounded,
                        color: Colors.white),
                    onPressed:
                        widget.onBack ?? () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      track.displayName,
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 20,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      track.isFavorite
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      color: const Color(0xFFD4A055),
                    ),
                    onPressed: _toggleFavorite,
                  ),
                ],
              ),
            ),
            const Spacer(),
            // Circular player UI with seek bar
            CircularSeekBar(
              progress: progress.clamp(0.0, 1.0),
              onChanged: (v) {
                setState(() {
                  _isSeeking = true;
                  _current = _total * v;
                });
              },
              onChangeEnd: _onSeek,
              child: track.albumArtPath != null &&
                      File(track.albumArtPath!).existsSync()
                  ? ClipOval(
                      child: Image.file(
                        File(track.albumArtPath!),
                        width: 200,
                        height: 200,
                        fit: BoxFit.cover,
                      ),
                    )
                  : Container(
                      width: 200,
                      height: 200,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black26,
                      ),
                      child: const Center(
                        child: Icon(Icons.music_note,
                            size: 100, color: Color(0xFFD4A055)),
                      ),
                    ),
            ),
            const SizedBox(height: 24),
            // Timeline
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_formatDuration(_current),
                      style: const TextStyle(color: Colors.white70)),
                  Text(_formatDuration(_total),
                      style: const TextStyle(color: Colors.white70)),
                ],
              ),
            ),
            const Spacer(),
            // Controls and info
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                children: [
                  Text(
                    track.displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 22,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    track.displayArtist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 16,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 32),
                  // Controls
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        icon: Icon(Icons.shuffle,
                            color: _isShuffle
                                ? const Color(0xFFD4A055)
                                : Colors.white38),
                        onPressed: () async {
                          final enable = !_isShuffle;
                          setState(() => _isShuffle = enable);
                          await _audioPlayer.setShuffleModeEnabled(enable);
                          if (enable) {
                            await _audioPlayer.shuffle();
                          }
                        },
                      ),
                      const SizedBox(width: 16),
                      IconButton(
                        icon: const Icon(Icons.skip_previous_rounded,
                            color: Colors.white, size: 40),
                        onPressed: () async {
                          if (_audioPlayer.hasPrevious) {
                            await _audioPlayer.seekToPrevious();
                          } else {
                            final length = _audioPlayer.sequence?.length ?? 0;
                            if (length > 0) {
                              await _audioPlayer.seek(Duration.zero,
                                  index: length - 1);
                            }
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: Icon(
                          _isPlaying
                              ? Icons.pause_circle_filled
                              : Icons.play_circle_filled,
                          color: const Color(0xFFD4A055),
                          size: 64,
                        ),
                        onPressed: () async {
                          if (_isPlaying) {
                            await _audioPlayer.pause();
                          } else {
                            await _audioPlayer.play();
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.skip_next_rounded,
                            color: Colors.white, size: 40),
                        onPressed: () async {
                          if (_audioPlayer.hasNext) {
                            await _audioPlayer.seekToNext();
                          } else {
                            final length = _audioPlayer.sequence?.length ?? 0;
                            if (length > 0) {
                              await _audioPlayer.seek(Duration.zero, index: 0);
                            }
                          }
                        },
                      ),
                      const SizedBox(width: 16),
                      IconButton(
                        icon: Icon(Icons.repeat,
                            color: _isRepeat
                                ? const Color(0xFFD4A055)
                                : Colors.white38),
                        onPressed: () {
                          setState(() => _isRepeat = !_isRepeat);
                          _audioPlayer.setLoopMode(
                              _isRepeat ? LoopMode.one : LoopMode.off);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(d.inMinutes.remainder(60));
    final seconds = twoDigits(d.inSeconds.remainder(60));
    return '$minutes:$seconds';
  }
}

class CircularSeekBar extends StatefulWidget {
  final double progress; // 0.0 - 1.0
  final Widget child;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  const CircularSeekBar(
      {super.key,
      required this.progress,
      required this.child,
      this.onChanged,
      this.onChangeEnd});

  @override
  State<CircularSeekBar> createState() => _CircularSeekBarState();
}

class _CircularSeekBarState extends State<CircularSeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onPanStart: (details) {
        _updateDrag(details.localPosition);
      },
      onPanUpdate: (details) {
        _updateDrag(details.localPosition);
      },
      onPanEnd: (details) {
        if (widget.onChangeEnd != null && _dragValue != null) {
          widget.onChangeEnd!(_dragValue!.clamp(0.0, 1.0));
        }
        setState(() => _dragValue = null);
      },
      child: SizedBox(
        width: 260,
        height: 260,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: const Size(260, 260),
              painter: _SeekBarPainter(progress: _dragValue ?? widget.progress),
            ),
            widget.child,
          ],
        ),
      ),
    );
  }

  void _updateDrag(Offset localPosition) {
    const center = Offset(130, 130);
    final dx = localPosition.dx - center.dx;
    final dy = localPosition.dy - center.dy;
    double angle = atan2(dy, dx) + pi / 2;
    if (angle < 0) angle += 2 * pi;
    double percent = angle / (2 * pi);
    setState(() => _dragValue = percent);
    if (widget.onChanged != null) widget.onChanged!(percent);
  }
}

class _SeekBarPainter extends CustomPainter {
  final double progress;
  _SeekBarPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 8;
    final bgPaint = Paint()
      ..color = Colors.white10
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8;
    final fgPaint = Paint()
      ..color = const Color(0xFFD4A055)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    // Draw background circle
    canvas.drawCircle(center, radius, bgPaint);
    // Draw progress arc
    final sweepAngle = 2 * pi * progress;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -pi / 2,
      sweepAngle,
      false,
      fgPaint,
    );
    // Draw thumb
    final thumbAngle = -pi / 2 + sweepAngle;
    final thumbX = center.dx + radius * cos(thumbAngle);
    final thumbY = center.dy + radius * sin(thumbAngle);
    final thumbPaint = Paint()..color = const Color(0xFFD4A055);
    canvas.drawCircle(Offset(thumbX, thumbY), 10, thumbPaint);
  }

  @override
  bool shouldRepaint(covariant _SeekBarPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
