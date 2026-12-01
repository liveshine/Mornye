part of 'music_player_service.dart';

/// Network Library playback streams from the configured server. Scanning
/// stores tags and artwork separately; the player must not prefetch whole
/// audio files into the device cache.
class _MusicPrefetch {
  _MusicPrefetch(MusicPlayerHandler handler) {
    // Remove whole-song copies left by earlier versions. This does not touch
    // scanned metadata, embedded artwork or files explicitly saved offline.
    final cache = handler._dependencies.networkCache();
    if (cache != null) unawaited(cache.clear());
  }

  /// No automatic full-track download is performed after playback starts.
  void onPosition(Duration position) {}

  /// Never wait for a complete local copy; start the network stream directly.
  Future<bool> ready(PlayableMedia media, Duration within) async => false;

  /// USB/network playback falls back to the server stream rather than storing
  /// a whole song on the device.
  Future<bool> whole(
    String source,
    bool Function() current, {
    Duration within = const Duration(seconds: 60),
  }) async => false;

  /// Never substitute an app-cache copy for the configured server source.
  Future<String?> lookup(String source) async => null;

  bool owns(String path) => false;

  Future<void> invalidate(String source) async {}

  /// There are no network-audio downloads to stop when playback ends.
  void stop() {}
}
