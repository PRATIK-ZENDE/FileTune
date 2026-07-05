import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/track_storage_service.dart';
import '../models/track_info.dart';

class MusicAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  final AudioPlayer _player = AudioPlayer();
  late TrackStorageService _storageService;
  bool _isInitialized = false;

  AudioPlayer get player => _player;

  MusicAudioHandler() {
    _initializeStorage();
    _notifyAudioHandlerAboutPlaybackEvents();
    _listenForCurrentSongIndexChanges();
    _listenForSequenceStateChanges();
    _listenForDurationChanges();
    _listenForLoopModeChanges();
    _listenForShuffleModeChanges();
  }

  Future<void> _initializeStorage() async {
    final prefs = await SharedPreferences.getInstance();
    _storageService = TrackStorageService(prefs);
    _isInitialized = true;
  }

  void _notifyAudioHandlerAboutPlaybackEvents() {
    _player.playbackEventStream.listen((event) {
      final playing = _player.playing;

      playbackState.add(
        playbackState.value.copyWith(
          controls: [
            MediaControl.skipToPrevious,
            if (playing) MediaControl.pause else MediaControl.play,
            MediaControl.skipToNext,
          ],
          systemActions: const {
            // Seek bar + press/hold seek.
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,

            // Ensure Android treats these as enabled actions.
            MediaAction.skipToPrevious,
            MediaAction.skipToNext,
            MediaAction.setShuffleMode,
            MediaAction.setRepeatMode,
            MediaAction.custom,
          },
          androidCompactActionIndices: const [0, 1, 2],
          processingState: _transformProcessingState(_player.processingState),
          playing: playing,
          updatePosition: _player.position,
          bufferedPosition: event.bufferedPosition,
          speed: _player.speed,
          queueIndex: event.currentIndex,
          shuffleMode: _player.shuffleModeEnabled
              ? AudioServiceShuffleMode.all
              : AudioServiceShuffleMode.none,
          repeatMode: _repeatModeFromLoopMode(_player.loopMode),
        ),
      );
    });
  }

  void _listenForLoopModeChanges() {
    _player.loopModeStream.listen((loopMode) {
      playbackState.add(
        playbackState.value.copyWith(
          repeatMode: _repeatModeFromLoopMode(loopMode),
        ),
      );
    });
  }

  void _listenForShuffleModeChanges() {
    _player.shuffleModeEnabledStream.listen((enabled) {
      playbackState.add(
        playbackState.value.copyWith(
          shuffleMode: enabled
              ? AudioServiceShuffleMode.all
              : AudioServiceShuffleMode.none,
        ),
      );
    });
  }

  AudioServiceRepeatMode _repeatModeFromLoopMode(LoopMode loopMode) {
    switch (loopMode) {
      case LoopMode.off:
        return AudioServiceRepeatMode.none;
      case LoopMode.one:
        return AudioServiceRepeatMode.one;
      case LoopMode.all:
        return AudioServiceRepeatMode.all;
    }
  }

  void _listenForDurationChanges() {
    _player.durationStream.listen((duration) {
      final index = _player.currentIndex;
      final currentQueue = queue.value;
      if (duration == null || index == null) return;
      if (index < 0 || index >= currentQueue.length) return;

      final updatedItem = currentQueue[index].copyWith(duration: duration);
      final updatedQueue = [...currentQueue];
      updatedQueue[index] = updatedItem;
      queue.add(updatedQueue);
      mediaItem.add(updatedItem);
    });
  }

  void _listenForCurrentSongIndexChanges() {
    _player.currentIndexStream.listen((index) {
      if (index == null) return;
      final items = queue.value;
      if (index < 0 || index >= items.length) return;
      mediaItem.add(items[index]);
    });
  }

  void _listenForSequenceStateChanges() {
    _player.sequenceStateStream.listen((sequenceState) {
      final sequence = sequenceState?.effectiveSequence;
      if (sequence == null) {
        queue.add(const []);
        return;
      }

      // The audio sources carry immutable MediaItem tags which may not include
      // duration (we often don't know it until playback starts). We merge any
      // previously learned metadata (e.g., duration) from our current queue to
      // prevent Android from hiding the notification seek bar after track
      // changes.
      final previousById = <String, MediaItem>{
        for (final item in queue.value) item.id: item,
      };

      final items = sequence
          .map((source) => source.tag)
          .whereType<MediaItem>()
          .map((tag) {
        final previous = previousById[tag.id];
        if (previous == null) return tag;
        return tag.copyWith(
          duration: tag.duration ?? previous.duration,
          artUri: tag.artUri ?? previous.artUri,
          artist: tag.artist ?? previous.artist,
          album: tag.album ?? previous.album,
        );
      }).toList(growable: false);

      queue.add(items);

      final index = sequenceState?.currentIndex;
      if (index != null && index >= 0 && index < items.length) {
        mediaItem.add(items[index]);
      }
    });
  }

  AudioProcessingState _transformProcessingState(ProcessingState state) {
    switch (state) {
      case ProcessingState.idle:
        return AudioProcessingState.idle;
      case ProcessingState.loading:
        return AudioProcessingState.loading;
      case ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ProcessingState.ready:
        return AudioProcessingState.ready;
      case ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    return super.stop();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (_player.hasNext) {
      await _player.seekToNext();
      return;
    }

    final length = _player.sequence?.length ?? 0;
    if (length > 0) {
      await _player.seek(Duration.zero, index: 0);
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_player.hasPrevious) {
      await _player.seekToPrevious();
      return;
    }

    final length = _player.sequence?.length ?? 0;
    if (length > 0) {
      await _player.seek(Duration.zero, index: length - 1);
    }
  }

  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    switch (name) {
      case 'shuffle':
        final enable = !_player.shuffleModeEnabled;
        await _player.setShuffleModeEnabled(enable);
        if (enable) {
          await _player.shuffle();
        }
        return;
      case 'repeat':
        // Cycle: off -> all -> one -> off
        final next = switch (_player.loopMode) {
          LoopMode.off => LoopMode.all,
          LoopMode.all => LoopMode.one,
          LoopMode.one => LoopMode.off,
        };
        await _player.setLoopMode(next);
        return;
      case 'favorite':
        if (!_isInitialized) return;
        final current = mediaItem.value;
        if (current == null) return;

        // Load all tracks and toggle favorite
        final tracks = _storageService.loadTracks();
        final trackIndex = tracks.indexWhere((t) => t.path == current.id);
        if (trackIndex != -1) {
          final track = tracks[trackIndex];
          final updatedTrack = TrackInfo(
            path: track.path,
            name: track.name,
            artist: track.artist,
            duration: track.duration,
            lastModified: track.lastModified,
            albumArtPath: track.albumArtPath,
            isFavorite: !track.isFavorite,
          );
          tracks[trackIndex] = updatedTrack;
          _storageService.saveTracks(tracks);
        }
        return;
      default:
        return;
    }
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    switch (repeatMode) {
      case AudioServiceRepeatMode.none:
        await _player.setLoopMode(LoopMode.off);
        return;
      case AudioServiceRepeatMode.one:
        await _player.setLoopMode(LoopMode.one);
        return;
      case AudioServiceRepeatMode.all:
        await _player.setLoopMode(LoopMode.all);
        return;
      case AudioServiceRepeatMode.group:
        // Not supported by just_audio.
        await _player.setLoopMode(LoopMode.all);
        return;
    }
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enable = shuffleMode == AudioServiceShuffleMode.all;
    await _player.setShuffleModeEnabled(enable);
    if (enable) {
      await _player.shuffle();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) =>
      _player.seek(Duration.zero, index: index);

  @override
  Future<void> onTaskRemoved() async {
    // Stop playback when the app is swiped away from recent apps.
    await _player.stop();
    await _player.dispose();
    await super.stop();
  }
}
