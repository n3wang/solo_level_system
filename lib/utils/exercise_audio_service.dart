// lib/utils/exercise_audio_service.dart
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Service for finding and playing exercise audio files
class ExerciseAudioService {
  static final ExerciseAudioService _instance =
      ExerciseAudioService._internal();
  factory ExerciseAudioService() => _instance;
  ExerciseAudioService._internal();

  final AudioPlayer _audioPlayer = AudioPlayer();
  final String _audioBasePath = 'audio/workouts';

  String _normalizeAssetPath(String audioFile) {
    var path = audioFile.trim();

    if (path.startsWith('assets/')) {
      // Already an asset path
    } else if (path.startsWith('audio/')) {
      path = 'assets/$path';
    } else {
      path = 'assets/$_audioBasePath/$path';
    }

    if (!path.endsWith('.mp3')) {
      path = '$path.mp3';
    }

    return path;
  }

  String _bundleLoadKey(String assetPath) {
    if (kIsWeb && assetPath.startsWith('assets/')) {
      return assetPath.substring('assets/'.length);
    }

    return assetPath;
  }

  /// Get the audio file path from an exercise's audioFile field
  /// Returns the full path to the audio file if it exists
  Future<String?> getExerciseAudioPath(String? audioFile) async {
    print('[AudioService] getExerciseAudioPath called with: $audioFile');

    if (audioFile == null || audioFile.isEmpty) {
      print('[AudioService] audioFile is null or empty');
      return null;
    }

    print('[AudioService] Processing audioFile from model: "$audioFile"');

    // If audioFile already includes the path, normalize it
    if (audioFile.startsWith('assets/') || audioFile.startsWith('audio/')) {
      final audioPath = _normalizeAssetPath(audioFile);
      final bundleKey = _bundleLoadKey(audioPath);
      print(
        '[AudioService] audioFile starts with "assets/" or "audio/", checking path: $audioPath',
      );
      if (bundleKey != audioPath) {
        print('[AudioService] Web bundle key: $bundleKey');
      }
      try {
        await rootBundle.load(bundleKey);
        print('[AudioService] ✓ Audio file FOUND at: $audioPath');
        return audioPath;
      } catch (e) {
        print('[AudioService] ✗ Audio file NOT FOUND at: $audioPath');
        print('[AudioService] Error: $e');
        return null;
      }
    }

    // Otherwise, assume it's in the workouts folder
    final finalPath = _normalizeAssetPath(audioFile);
    final bundleKey = _bundleLoadKey(finalPath);
    print(
      '[AudioService] audioFile does not start with "audio/", constructing path: $finalPath',
    );
    if (bundleKey != finalPath) {
      print('[AudioService] Web bundle key: $bundleKey');
    }

    try {
      await rootBundle.load(bundleKey);
      print('[AudioService] ✓ Audio file FOUND at: $finalPath');
      return finalPath;
    } catch (e) {
      print('[AudioService] ✗ Audio file NOT FOUND at: $finalPath');
      print('[AudioService] Error: $e');
      return null;
    }
  }

  /// Play exercise audio using the audioFile from ExerciseModel
  Future<void> playExerciseAudio(String? audioFile) async {
    print(
      '[AudioService] playExerciseAudio called with audioFile from model: "$audioFile"',
    );

    if (audioFile == null || audioFile.isEmpty) {
      print('[AudioService] ✗ Cannot play audio: audioFile is null or empty');
      return;
    }

    print('[AudioService] Resolving audio file path...');
    final audioPath = await getExerciseAudioPath(audioFile);

    if (audioPath == null) {
      print(
        '[AudioService] ✗ Cannot play audio: file not found for "$audioFile"',
      );
      print('[AudioService] Original audioFile from model was: "$audioFile"');
      return;
    }

    print('[AudioService] ✓ Resolved path: "$audioPath"');
    print('[AudioService] Attempting to play audio from: "$audioPath"');
    print('[AudioService] Platform: ${kIsWeb ? "Web" : "Mobile/Desktop"}');

    try {
      // Stop any currently playing audio
      await _audioPlayer.stop();
      // Set volume to ensure audio plays
      await _audioPlayer.setVolume(1.0);

      // Verify file exists and is readable before playing
      try {
        final bundleKey = _bundleLoadKey(audioPath);
        final bytes = await rootBundle.load(bundleKey);
        print('[AudioService] ✓ File verified: ${bytes.lengthInBytes} bytes');
        if (bytes.lengthInBytes == 0) {
          print('[AudioService] ✗ File is empty (0 bytes) - cannot play');
          return;
        }
      } catch (e) {
        print('[AudioService] ✗ Cannot verify file before playing: $e');
        return;
      }

      // Play the audio - use different source types for web vs mobile
      if (kIsWeb) {
        // On web, use UrlSource with the asset path
        print('[AudioService] Web: Using UrlSource("$audioPath")');
        await _audioPlayer.play(UrlSource(audioPath));
      } else {
        // On mobile/desktop, use AssetSource
        print('[AudioService] Mobile: Using AssetSource("$audioPath")');
        await _audioPlayer.play(AssetSource(audioPath));
      }
      print(
        '[AudioService] ✓ Successfully started playing audio: "$audioPath"',
      );
    } catch (e) {
      print('[AudioService] ✗ Failed to play exercise audio at "$audioPath"');
      print('[AudioService] Error type: ${e.runtimeType}');
      print('[AudioService] Error details: $e');

      // On web, provide helpful debugging info
      if (kIsWeb) {
        print('[AudioService] Web troubleshooting:');
        print('[AudioService]   1. Check if file exists at: assets/$audioPath');
        print(
          '[AudioService]   2. Audio format must be web-compatible (MP3, OGG, WAV)',
        );
        print('[AudioService]   3. Try: flutter clean && flutter pub get');
      }
    }
  }

  /// Helper method to play audio with proper source for web/mobile
  Future<void> _playAudioSource(String assetPath) async {
    final normalizedPath = _normalizeAssetPath(assetPath);
    if (kIsWeb) {
      await _audioPlayer.play(UrlSource(normalizedPath));
    } else {
      await _audioPlayer.play(AssetSource(normalizedPath));
    }
  }

  /// Play a break sound effect
  Future<void> playBreakSound() async {
    try {
      await _audioPlayer.stop();
      await _audioPlayer.setVolume(1.0);
      await _playAudioSource('audio/sfx/break_time.mp3');
      print('Playing break sound');
    } catch (e) {
      print('Failed to play break sound: $e');
    }
  }

  /// Play countdown audio for a specific number (1-5)
  Future<void> playCountdown(int number) async {
    if (number < 1 || number > 5) {
      print('Invalid countdown number: $number (must be 1-5)');
      return;
    }

    try {
      await _audioPlayer.stop();
      await _audioPlayer.setVolume(1.0);
      await _playAudioSource('audio/sfx/$number.mp3');
      print('Playing countdown: $number');
    } catch (e) {
      print('Failed to play countdown $number: $e');
    }
  }

  /// Play "5 seconds left" audio
  Future<void> play5SecondsLeft() async {
    try {
      await _audioPlayer.stop();
      await _audioPlayer.setVolume(1.0);
      await _playAudioSource('audio/sfx/5_seconds_left.mp3');
      print('Playing 5 seconds left warning');
    } catch (e) {
      print('Failed to play 5 seconds left sound: $e');
    }
  }

  /// Play workout complete audio
  Future<void> playWorkoutComplete() async {
    try {
      await _audioPlayer.stop();
      await _audioPlayer.setVolume(1.0);
      await _playAudioSource('audio/sfx/workout_complete.mp3');
      print('Playing workout complete sound');
    } catch (e) {
      print('Failed to play workout complete sound: $e');
    }
  }

  /// Stop any currently playing audio
  Future<void> stop() async {
    try {
      await _audioPlayer.stop();
    } catch (e) {
      print('Failed to stop audio: $e');
    }
  }

  /// Dispose the audio player
  void dispose() {
    _audioPlayer.dispose();
  }
}
