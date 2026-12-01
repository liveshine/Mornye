import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_browse_provider.dart';

void main() {
  test(
    'artist album fallback groups scanned songs and keeps cover artwork',
    () {
      final songs = [
        UnifiedLibraryItem(
          id: 'one',
          trackName: 'One',
          artistName: 'Artist',
          albumName: 'First Album',
          localCoverPath: '/covers/first.jpg',
          filePath: 'network://nas/First/one.flac',
          addedAt: DateTime.utc(2026, 1, 1),
          source: LibraryItemSource.local,
        ),
        UnifiedLibraryItem(
          id: 'two',
          trackName: 'Two',
          artistName: 'Artist',
          albumName: 'First Album',
          filePath: 'network://nas/First/two.flac',
          addedAt: DateTime.utc(2026, 1, 2),
          source: LibraryItemSource.local,
        ),
        UnifiedLibraryItem(
          id: 'three',
          trackName: 'Three',
          artistName: 'Artist',
          albumName: 'Second Album',
          filePath: 'network://nas/Second/three.flac',
          addedAt: DateTime.utc(2026, 2, 1),
          source: LibraryItemSource.local,
        ),
      ];

      final entries = artistAlbumBrowseEntries(songs, search: '', sort: 'a-z');

      expect(entries.map((entry) => entry.name), [
        'First Album',
        'Second Album',
      ]);
      expect(entries.first.trackCount, 2);
      expect(entries.first.cover, '/covers/first.jpg');
      expect(entries.first.samplePath, 'network://nas/First/one.flac');
    },
  );

  test('artist album fallback filters albums by the entered search', () {
    final songs = [
      UnifiedLibraryItem(
        id: 'one',
        trackName: 'One',
        artistName: 'Artist',
        albumName: 'First Album',
        filePath: 'network://nas/First/one.flac',
        addedAt: DateTime.utc(2026),
        source: LibraryItemSource.local,
      ),
      UnifiedLibraryItem(
        id: 'two',
        trackName: 'Two',
        artistName: 'Artist',
        albumName: 'Second Album',
        filePath: 'network://nas/Second/two.flac',
        addedAt: DateTime.utc(2026),
        source: LibraryItemSource.local,
      ),
    ];

    final entries = artistAlbumBrowseEntries(
      songs,
      search: 'second',
      sort: 'a-z',
    );

    expect(entries.map((entry) => entry.name), ['Second Album']);
  });
}
