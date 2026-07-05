import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter/material.dart';

import 'music_audio_handler.dart';

class AudioPlayerService {
  static final AudioPlayerService _instance = AudioPlayerService._internal();
  factory AudioPlayerService() => _instance;

  MusicAudioHandler? _handler;
  AudioHandler get handler {
    final handler = _handler;
    if (handler == null) {
      throw StateError('AudioPlayerService not initialized');
    }
    return handler;
  }

  AudioPlayer get player {
    final handler = _handler;
    if (handler == null) {
      throw StateError('AudioPlayerService not initialized');
    }
    return handler.player;
  }

  AudioPlayerService._internal();
  Future<void> initialize() async {
    if (_handler != null) return;

    _handler = await AudioService.init(
      builder: () => MusicAudioHandler(),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.example.music_app.channel.audio',
        androidNotificationChannelName: 'FileTune',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: true,
        notificationColor: Color(0xFF00D9FF),
        androidNotificationIcon: 'drawable/ic_notification',
      ),
    );
  }
}
