import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;

typedef LibraryBrowseRequest = ({
  bool artists,
  String? artist,
  String search,
  String sort,
  int limit,
  String? completeness,
});

class LibraryBrowseEntry {
  final String source;
  final String key;
  final String name;
  final String artist;
  final String? cover;
  final String samplePath;
  final int trackCount;
  final AlbumCompleteness? completeness;

  /// An album's release year when its songs carry one.
  final int? year;

  /// When an album's newest song was added, as the Recently Added sort
  /// reads it.
  final DateTime? addedAt;

  const LibraryBrowseEntry({
    required this.source,
    required this.key,
    required this.name,
    required this.artist,
    this.cover,
    required this.samplePath,
    required this.trackCount,
    this.completeness,
    this.year,
    this.addedAt,
  });

  factory LibraryBrowseEntry.fromRow(
    Map<String, dynamic> row, {
    required bool isArtist,
  }) {
    final artist = row['artist_name'] as String? ?? '';
    final localCover = row['cover_path'] as String?;
    return LibraryBrowseEntry(
      source: row['queue_source'] as String? ?? '',
      key: (row[isArtist ? 'artist_key' : 'album_key'] as String?) ?? '',
      name: isArtist ? artist : row['album_name'] as String? ?? '',
      artist: artist,
      cover: localCover?.isNotEmpty == true
          ? localCover
          : row['cover_url'] as String?,
      samplePath: row['sample_file_path'] as String? ?? '',
      trackCount: (row['track_count'] as num?)?.toInt() ?? 0,
      completeness: AlbumCompleteness.fromRow(row),
      year: isArtist ? null : _releaseYear(row['sort_release']),
      addedAt: isArtist ? null : _addedAt(row['sort_added']),
    );
  }

  /// Milliseconds since the epoch; 0 marks an unknown time.
  static DateTime? _addedAt(Object? value) => switch (value) {
    final num ms when ms > 0 => DateTime.fromMillisecondsSinceEpoch(ms.toInt()),
    _ => null,
  };

  /// The year sorts write as a number, the others as the newest date.
  static int? _releaseYear(Object? value) {
    final year = switch (value) {
      num() => value.toInt(),
      String() when value.length >= 4 => int.tryParse(value.substring(0, 4)),
      _ => null,
    };
    return year != null && year > 0 && year < 10000 ? year : null;
  }
}

/// Groups the same artist-song rows used by the Songs tab into album cards.
List<LibraryBrowseEntry> artistAlbumBrowseEntries(
  List<UnifiedLibraryItem> songs, {
  required String search,
  required String sort,
}) {
  String ownerOf(UnifiedLibraryItem item) {
    final albumArtist =
        item.historyItem?.albumArtist ?? item.localItem?.albumArtist;
    final value = albumArtist?.trim() ?? '';
    return value.isEmpty ? item.artistName.trim() : value;
  }

  final groups = <String, List<UnifiedLibraryItem>>{};
  for (final song in songs) {
    final album = song.albumName.trim();
    if (album.isEmpty) continue;
    final owner = ownerOf(song);
    final key =
        '${sqlite.normalizeLookupText(album)}|'
        '${sqlite.normalizeLookupText(owner)}';
    groups.putIfAbsent(key, () => []).add(song);
  }

  final query = sqlite.normalizeLookupText(search);
  final entries = <LibraryBrowseEntry>[];
  for (final entry in groups.entries) {
    final items = entry.value;
    final first = items.first;
    final name = first.albumName.trim();
    final artist = ownerOf(first);
    if (query.isNotEmpty &&
        !sqlite.normalizeLookupText('$name $artist').contains(query)) {
      continue;
    }
    String? cover;
    for (final item in items) {
      final candidate = item.localCoverPath ?? item.coverUrl;
      if (candidate != null && candidate.trim().isNotEmpty) {
        cover = candidate;
        break;
      }
    }
    String? releaseDate;
    for (final item in items) {
      final candidate =
          item.historyItem?.releaseDate ?? item.localItem?.releaseDate;
      if (candidate != null && candidate.trim().isNotEmpty) {
        releaseDate = candidate;
        break;
      }
    }
    final yearText = releaseDate?.trim() ?? '';
    final year = yearText.length >= 4
        ? int.tryParse(yearText.substring(0, 4))
        : null;
    final latest = items
        .map((item) => item.addedAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    entries.add(
      LibraryBrowseEntry(
        source: first.source.name,
        key: entry.key,
        name: name,
        artist: artist,
        cover: cover,
        samplePath: first.filePath,
        trackCount: items.length,
        year: year != null && year > 0 && year < 10000 ? year : null,
        addedAt: latest,
      ),
    );
  }

  int compareName(LibraryBrowseEntry a, LibraryBrowseEntry b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());
  switch (sort) {
    case 'z-a':
    case 'album-desc':
      entries.sort((a, b) => compareName(b, a));
      break;
    case 'latest':
    case 'added-desc':
      entries.sort(
        (a, b) => (b.addedAt?.millisecondsSinceEpoch ?? 0).compareTo(
          a.addedAt?.millisecondsSinceEpoch ?? 0,
        ),
      );
      break;
    case 'oldest':
    case 'added-asc':
      entries.sort(
        (a, b) => (a.addedAt?.millisecondsSinceEpoch ?? 0).compareTo(
          b.addedAt?.millisecondsSinceEpoch ?? 0,
        ),
      );
      break;
    case 'release-newest':
      entries.sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
      break;
    case 'release-oldest':
      entries.sort((a, b) => (a.year ?? 0).compareTo(b.year ?? 0));
      break;
    default:
      entries.sort(compareName);
  }
  return entries;
}

typedef LibraryBrowsePageRequest = ({
  LibraryBrowseRequest browse,
  int offset,
  QueueLibraryDbCursor? cursor,
  bool includeLocal,
});

class LibraryBrowsePage {
  final List<LibraryBrowseEntry> entries;
  final QueueLibraryDbCursor? nextCursor;

  const LibraryBrowsePage(this.entries, {this.nextCursor});

  factory LibraryBrowsePage.fromRows(
    List<Map<String, dynamic>> rows, {
    required bool artists,
    QueueLibraryDbCursor? nextCursor,
  }) => LibraryBrowsePage(
    rows
        .map((row) => LibraryBrowseEntry.fromRow(row, isArtist: artists))
        .toList(growable: false),
    nextCursor: nextCursor,
  );
}

class LibraryBrowseState {
  final List<LibraryBrowseEntry> entries;
  final bool hasMore;
  final bool isLoadingMore;
  final Object? loadMoreError;

  const LibraryBrowseState(
    this.entries, {
    required this.hasMore,
    this.isLoadingMore = false,
    this.loadMoreError,
  });
}

QueueLibraryDbQuery libraryBrowseQuery(LibraryBrowsePageRequest request) =>
    QueueLibraryDbQuery(
      limit: request.browse.limit,
      offset: request.offset,
      cursor: request.cursor,
      includeSingleTrackAlbums: true,
      creditedArtist: request.browse.artist,
      searchQuery: request.browse.search,
      sortMode: request.browse.sort,
      includeLocal: request.includeLocal,
      metadata: request.browse.completeness,
    );

/// One bounded read; callers retain earlier pages instead of querying a prefix.
final libraryBrowsePageLoaderProvider =
    Provider<Future<LibraryBrowsePage> Function(LibraryBrowsePageRequest)>(
      (ref) => (request) async {
        final query = libraryBrowseQuery(request);
        if (request.browse.artists) {
          return LibraryBrowsePage.fromRows(
            await LibraryDatabase.instance.getQueueArtistPage(query),
            artists: true,
          );
        }
        try {
          final page = await LibraryDatabase.instance.getQueueAlbumPageResult(
            query,
          );
          return LibraryBrowsePage.fromRows(
            page.rows,
            artists: false,
            nextCursor: page.nextCursor,
          );
        } catch (error, stack) {
          final artist = request.browse.artist;
          // The artist Songs tab reads from readLibraryArtistSongs. Reuse that
          // working path if only the aggregate album page fails for this artist.
          if (artist == null ||
              artist.trim().isEmpty ||
              request.browse.completeness != null) {
            Error.throwWithStackTrace(error, stack);
          }
          final songs = await readLibraryArtistSongs(
            artist: artist,
            includeLocal: request.includeLocal,
          );
          final entries = artistAlbumBrowseEntries(
            songs,
            search: request.browse.search,
            sort: request.browse.sort,
          );
          return LibraryBrowsePage(
            entries
                .skip(request.offset)
                .take(request.browse.limit)
                .toList(growable: false),
          );
        }
      },
    );

final libraryBrowseProvider = AsyncNotifierProvider.autoDispose
    .family<LibraryBrowseNotifier, LibraryBrowseState, LibraryBrowseRequest>(
      LibraryBrowseNotifier.new,
    );

class LibraryBrowseNotifier extends AsyncNotifier<LibraryBrowseState> {
  LibraryBrowseNotifier(this.request);

  static const _refreshPageLimit = 200;

  final LibraryBrowseRequest request;
  List<LibraryBrowseEntry> _rows = const [];
  QueueLibraryDbCursor? _cursor;
  bool _hasMore = false;
  bool _loadingMore = false;
  bool _includeLocal = true;
  int _generation = 0;

  LibraryBrowsePageRequest _pageRequest(
    int offset,
    QueueLibraryDbCursor? cursor, {
    int? limit,
  }) => (
    browse: limit == null || limit == request.limit
        ? request
        : (
            artists: request.artists,
            artist: request.artist,
            search: request.search,
            sort: request.sort,
            limit: limit,
            completeness: request.completeness,
          ),
    offset: offset,
    cursor: request.artists ? null : cursor,
    includeLocal: _includeLocal,
  );

  @override
  Future<LibraryBrowseState> build() async {
    assert(request.limit > 0);
    _includeLocal = ref.watch(
      settingsProvider.select((s) => s.localLibraryEnabled),
    );
    ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
    if (_includeLocal) {
      ref.watch(localLibraryProvider.select((s) => s.loadedIndexVersion));
    }
    final loadPage = ref.watch(libraryBrowsePageLoaderProvider);
    final generation = ++_generation;
    _loadingMore = false;
    // Refresh the loaded range in bounded reads. Keep the old range visible
    // until its replacement is ready, preserving the user's scroll position.
    final target = math.max(request.limit, _rows.length);
    // Replaying tiny scroll pages repeatedly recomputes album grouping after
    // an index revision. Larger refresh pages still cap each SQL transfer.
    final refreshLimit = _rows.length >= _refreshPageLimit
        ? math.max(1, _refreshPageLimit ~/ request.limit) * request.limit
        : request.limit;
    final rows = <LibraryBrowseEntry>[];
    QueueLibraryDbCursor? cursor;
    late LibraryBrowsePage page;
    late int pageLimit;
    do {
      pageLimit = math.min(
        refreshLimit,
        ((target - rows.length + request.limit - 1) ~/ request.limit) *
            request.limit,
      );
      page = await loadPage(
        _pageRequest(rows.length, cursor, limit: pageLimit),
      );
      if (!ref.mounted || generation != _generation) {
        return LibraryBrowseState(rows, hasMore: false);
      }
      rows.addAll(page.entries);
      cursor = page.nextCursor;
    } while (page.entries.length == pageLimit && rows.length < target);
    _rows = List.unmodifiable(rows);
    _cursor = cursor;
    _hasMore = page.entries.length == pageLimit;
    return LibraryBrowseState(_rows, hasMore: _hasMore);
  }

  Future<void> loadMore() async {
    final current = state;
    if (current.isLoading || current.hasError || _loadingMore || !_hasMore) {
      return;
    }
    final generation = _generation;
    _loadingMore = true;
    state = AsyncData(
      LibraryBrowseState(_rows, hasMore: _hasMore, isLoadingMore: true),
    );
    try {
      final page = await ref.read(libraryBrowsePageLoaderProvider)(
        _pageRequest(_rows.length, _cursor),
      );
      if (!ref.mounted || generation != _generation) return;
      _rows = List.unmodifiable([..._rows, ...page.entries]);
      _cursor = page.nextCursor;
      _hasMore = page.entries.length == request.limit;
      state = AsyncData(LibraryBrowseState(_rows, hasMore: _hasMore));
    } catch (error) {
      if (!ref.mounted || generation != _generation) return;
      state = AsyncData(
        LibraryBrowseState(_rows, hasMore: _hasMore, loadMoreError: error),
      );
    } finally {
      if (ref.mounted && generation == _generation) _loadingMore = false;
    }
  }
}
