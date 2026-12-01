import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/library_artist_name.dart';

/// Whether [item] is a song of the artist [artistKey] (a name as the
/// database compares it): the album artist, or one of the names the song's
/// artist tag lists.
bool libraryItemCreditsArtist(UnifiedLibraryItem item, String artistKey) {
  // A legacy or cached artist row can still carry a joined name. Treat each
  // member of that credit as an individual requested artist.
  final requested = splitArtistNames(artistKey)
      .map(libraryArtistKey)
      .where((key) => key.isNotEmpty)
      .toSet();
  if (requested.isEmpty) {
    final key = libraryArtistKey(artistKey);
    if (key.isNotEmpty) requested.add(key);
  }
  if (requested.isEmpty) return false;

  final albumArtist =
      item.historyItem?.albumArtist ?? item.localItem?.albumArtist;
  final albumCredits = splitArtistNames(albumArtist ?? '');
  if (albumCredits.any((name) => requested.contains(libraryArtistKey(name)))) {
    return true;
  }
  if (albumCredits.isEmpty &&
      requested.contains(libraryArtistKey(albumArtist))) {
    return true;
  }
  return splitArtistNames(item.artistName)
      .any((name) => requested.contains(libraryArtistKey(name)));
}

/// Every Library song of the artist with the given name, by title: the
/// songs of the artist's albums and the songs that credit the artist on
/// other albums.
final libraryArtistSongsProvider = FutureProvider.autoDispose
    .family<List<UnifiedLibraryItem>, String>((ref, artist) async {
      final includeLocal = watchLibrarySongs(ref);
      final key = libraryArtistKey(artist);
      if (key.isEmpty) return const [];

      // Query each member of a joined credit separately. This finds tracks
      // whose album artist or track artist contains just one member of that
      // value, while retaining one copy of each physical song.
      final names = splitArtistNames(artist);
      final queryNames = names.isEmpty ? [artist] : names;
      final byId = <String, UnifiedLibraryItem>{};
      for (final name in queryNames) {
        final songs = await readLibrarySongs(
          includeLocal: includeLocal,
          creditedArtist: name,
        );
        for (final song in songs) {
          byId.putIfAbsent(song.id, () => song);
        }
      }
      return [
        for (final song in byId.values)
          if (libraryItemCreditsArtist(song, artist)) song,
      ];
    });

/// Every Library song, by title, for the desktop All Artists page.
final libraryAllSongsProvider =
    FutureProvider.autoDispose<List<UnifiedLibraryItem>>(
      (ref) => readLibrarySongs(includeLocal: watchLibrarySongs(ref)),
    );
