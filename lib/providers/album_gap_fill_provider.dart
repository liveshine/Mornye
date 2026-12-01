import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/album_track_metadata.dart';
import 'package:mornye/utils/provider_resource_ids.dart';
import 'package:mornye/utils/string_utils.dart';

/// Finds the songs every incomplete Library album misses. Null when no
/// extension can look albums up. [onProgress] hears each album done.
typedef AlbumGapFinder =
    Future<AlbumGapFill?> Function({
      required void Function(int done, int total) onProgress,
      required bool Function() cancelled,
    });

/// The catalogs asked per album, so one no catalog knows costs few requests.
const _catalogsPerAlbum = 3;

class AlbumGapLookupResult {
  const AlbumGapLookupResult({
    required this.catalogsAvailable,
    this.tracks,
  });

  final bool catalogsAvailable;

  /// Null means no matching album edition was found. An empty list means the
  /// catalog edition matched and the Library already has every song.
  final List<Track>? tracks;
}

/// Looks up one selected incomplete album. The caller supplies the album rows
/// so this does not scan every album in the Library.
typedef AlbumGapLookup =
    Future<AlbumGapLookupResult> Function(AlbumGap album);

final albumGapLookupProvider = Provider<AlbumGapLookup>((ref) {
  return (album) async {
    final catalogs = metadataLookupOrder(
      extensionState: ref.read(extensionProvider),
      allMetadataProviders: ref
          .read(extensionProvider.notifier)
          .getAllMetadataProviders(),
      searchProvider: ref.read(settingsProvider).searchProvider,
    ).take(_catalogsPerAlbum).toList(growable: false);
    if (catalogs.isEmpty) {
      return const AlbumGapLookupResult(catalogsAvailable: false);
    }
    final tracks = await lookUpAlbumGap(
      album,
      providers: catalogs,
      search: (providerId, query) => PlatformBridge.customSearchWithExtension(
        providerId,
        query,
        options: const {'filter': 'album', 'limit': 20},
      ),
      songs: _catalogAlbumSongs,
    );
    return AlbumGapLookupResult(catalogsAvailable: true, tracks: tracks);
  };
});

const LibraryBrowseRequest _everyIncompleteAlbum = (
  artists: false,
  artist: null,
  search: '',
  sort: 'a-z',
  limit: 100000,
  completeness: incompleteAlbumFilter,
);

final albumGapFinderProvider = Provider<AlbumGapFinder>(
  (ref) => ({required onProgress, required cancelled}) async {
    final catalogs = metadataLookupOrder(
      extensionState: ref.read(extensionProvider),
      allMetadataProviders: ref
          .read(extensionProvider.notifier)
          .getAllMetadataProviders(),
      searchProvider: ref.read(settingsProvider).searchProvider,
    ).take(_catalogsPerAlbum).toList(growable: false);
    if (catalogs.isEmpty) return null;
    final albums = await _loadAlbumGaps(ref);
    onProgress(0, albums.length);
    return findMissingAlbumSongs(
      albums,
      cancelled: cancelled,
      onProgress: (done) => onProgress(done, albums.length),
      lookUp: (album) => lookUpAlbumGap(
        album,
        providers: catalogs,
        search: (providerId, query) => PlatformBridge.customSearchWithExtension(
          providerId,
          query,
          options: const {'filter': 'album', 'limit': 20},
        ),
        songs: _catalogAlbumSongs,
      ),
    );
  },
);

/// Every incomplete album once, with the places both the downloads and the
/// scanned songs hold.
Future<List<AlbumGap>> _loadAlbumGaps(Ref ref) async {
  final includeLocal = ref.read(settingsProvider).localLibraryEnabled;
  final page = await ref.read(libraryBrowsePageLoaderProvider)((
    browse: _everyIncompleteAlbum,
    offset: 0,
    cursor: null,
    includeLocal: includeLocal,
  ));
  final seen = <String>{};
  final albums = <AlbumGap>[];
  for (final entry in page.entries) {
    if (!seen.add(entry.key)) continue;
    albums.add(
      AlbumGap.fromRows(
        name: entry.name,
        artist: entry.artist,
        expected: entry.completeness?.expected,
        rows: [
          ...await HistoryDatabase.instance.getAlbumSlotRows(entry.key),
          if (includeLocal)
            ...await LibraryDatabase.instance.getAlbumSlotRows(entry.key),
        ],
      ),
    );
  }
  return albums;
}

/// The songs of a found catalog album, as its page lists and downloads them.
Future<List<Track>> _catalogAlbumSongs(
  String providerId,
  Map<String, dynamic> album,
) async {
  final id = '${album['id'] ?? album['spotify_id'] ?? ''}';
  if (id.isEmpty) return const [];
  final metadata = await PlatformBridge.getProviderMetadata(
    providerId,
    'album',
    stripPrefixedResourceId(id),
  );
  final info = metadata['album_info'] as Map<String, dynamic>? ?? metadata;
  final songs =
      (metadata['track_list'] ?? metadata['tracks']) as List<dynamic>? ??
      const [];
  final name =
      normalizeOptionalString(info['name']?.toString()) ??
      '${album['name'] ?? ''}';
  final cover =
      normalizeCoverReference(
        (info['cover_url'] ?? info['images'])?.toString(),
      ) ??
      normalizeCoverReference(album['images']?.toString());
  final total = info['total_tracks'] as int?;
  final artistId = (info['artist_id'] ?? info['artistId'])?.toString();
  final type = normalizeOptionalString(info['album_type']?.toString());
  return [
    for (final song in songs)
      albumTrackFromMetadata(
        albumTrackMetadata(
          song as Map<String, dynamic>,
          albumName: name,
          albumId: id,
          coverUrl: cover,
          totalTracks: total,
        ),
        albumId: id,
        artistId: artistId,
        albumType: type,
        totalTracks: total,
      ),
  ];
}
