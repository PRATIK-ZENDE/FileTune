import 'package:just_audio/just_audio.dart';

class SimpleAudioPlayer {
  final AudioPlayer player = AudioPlayer();

  Future<void> play() => player.play();
  Future<void> pause() => player.pause();
  Future<void> stop() => player.stop();
  Future<void> seek(Duration position) => player.seek(position);
  Future<void> skipToNext() => player.seekToNext();
  Future<void> skipToPrevious() => player.seekToPrevious();
  Future<void> setVolume(double volume) => player.setVolume(volume);
  Future<void> setAudioSource(AudioSource source) =>
      player.setAudioSource(source);

  Future<void> dispose() async {
    await player.dispose();
  }
}
