import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/network_storage_service.dart';

void main() {
  test('network scanning recognises every native tag-reader music format', () {
    for (final extension in const [
      'flac',
      'mp3',
      'm4a',
      'mp4',
      'aac',
      'ogg',
      'opus',
      'ape',
      'wv',
      'mpc',
      'wav',
      'aiff',
      'aif',
      'aifc',
    ]) {
      expect(
        NetworkEntry('Album/track.$extension', 'track.$extension').audio,
        isTrue,
        reason: 'Network music extension .$extension must be indexed',
      );
    }
  });

  test('directories and unrelated files are not treated as music', () {
    expect(
      NetworkEntry('Album/cover.jpg', 'cover.jpg').audio,
      isFalse,
    );
    expect(
      NetworkEntry('Album/notes.txt', 'notes.txt').audio,
      isFalse,
    );
    expect(
      NetworkEntry(
        'Album/Disc 1',
        'Disc 1',
        directory: true,
      ).audio,
      isFalse,
    );
  });

  test('network proxy advertises MIME types for additional music formats', () {
    expect(networkContentType('track.aifc'), 'audio/aiff');
    expect(networkContentType('track.ape'), 'audio/ape');
    expect(networkContentType('track.wv'), 'audio/wavpack');
    expect(networkContentType('track.mpc'), 'audio/musepack');
  });
}
