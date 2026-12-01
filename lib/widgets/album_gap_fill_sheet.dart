import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/album_gap_fill_provider.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

/// Looks up the songs every incomplete Library album misses, shows what it
/// found and, on the listener's word, queues them as an album page would.
Future<void> showAlbumGapFill(BuildContext context, WidgetRef ref) async {
  final title = context.l10n.albumGapsDownload;
  final tracks = await showAppBottomSheet<List<Track>>(
    context: context,
    // Over the tab bar and mini player, like the other sheets of Home.
    useRootNavigator: true,
    title: title,
    dialogSize: AppDialogSize.compact,
    builder: (_) => const _AlbumGapFillSheet(),
  );
  if (tracks == null || tracks.isEmpty || !context.mounted) return;
  await queueTracksSkippingDownloaded(
    context,
    ref,
    tracks,
    matchAlbum: true,
    artistNameForPicker: title,
  );
}

/// Looks up only the selected downloaded album, then lets the listener
/// choose whether to queue its missing songs.
Future<void> showAlbumGapFillForAlbum(
  BuildContext context,
  WidgetRef ref,
  AlbumGap album,
) async {
  final title = context.l10n.albumGapsDownload;
  final tracks = await showAppBottomSheet<List<Track>>(
    context: context,
    useRootNavigator: true,
    title: title,
    dialogSize: AppDialogSize.compact,
    builder: (_) => _SingleAlbumGapFillSheet(album: album),
  );
  if (tracks == null || tracks.isEmpty || !context.mounted) return;
  await queueTracksSkippingDownloaded(
    context,
    ref,
    tracks,
    matchAlbum: true,
    artistNameForPicker: album.name,
  );
}

class _SingleAlbumGapFillSheet extends ConsumerStatefulWidget {
  const _SingleAlbumGapFillSheet({required this.album});

  final AlbumGap album;

  @override
  ConsumerState<_SingleAlbumGapFillSheet> createState() =>
      _SingleAlbumGapFillSheetState();
}

class _SingleAlbumGapFillSheetState
    extends ConsumerState<_SingleAlbumGapFillSheet> {
  AlbumGapLookupResult? _result;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  Future<void> _search() async {
    try {
      final result = await ref.read(albumGapLookupProvider)(widget.album);
      if (!mounted) return;
      setState(() => _result = result);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final result = _result;
    final tracks = result?.tracks ?? const <Track>[];
    final finished = result != null || _error != null;
    final message = !finished
        ? l10n.albumGapsSearching(1, 1)
        : _error != null
        ? context.friendlyError(_error!)
        : result == null || !result.catalogsAvailable
        ? l10n.albumGapsNoCatalog
        : result.tracks == null
        ? l10n.albumGapsUnmatched(1)
        : tracks.isEmpty
        ? l10n.albumGapsNone
        : l10n.albumGapsFound(tracks.length, 1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message, style: theme.textTheme.bodyLarge),
          if (!finished) ...[
            const SizedBox(height: 16),
            AppProgressIndicator.linear(),
          ],
          if (tracks.isNotEmpty) ...[
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: tracks.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final track = tracks[index];
                  final number = track.trackNumber;
                  final disc = track.discNumber;
                  final position = number == null
                      ? null
                      : disc != null && disc > 1
                      ? 'Disc $disc · Track $number'
                      : 'Track $number';
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: position == null ? null : Text(position),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 24),
          if (tracks.isNotEmpty) ...[
            ExpressiveButton(
              onPressed: () => Navigator.pop(context, tracks),
              icon: const Icon(Icons.download),
              child: Text(l10n.albumGapsDownloadCount(tracks.length)),
            ),
            const SizedBox(height: 8),
          ],
          ExpressiveButton(
            text: true,
            onPressed: () => Navigator.pop(context),
            child: Text(
              finished && tracks.isEmpty ? l10n.dialogDone : l10n.dialogCancel,
            ),
          ),
        ],
      ),
    );
  }
}

class _AlbumGapFillSheet extends ConsumerStatefulWidget {
  const _AlbumGapFillSheet();

  @override
  ConsumerState<_AlbumGapFillSheet> createState() => _AlbumGapFillSheetState();
}

class _AlbumGapFillSheetState extends ConsumerState<_AlbumGapFillSheet> {
  int _done = 0;
  int? _total;
  bool _finished = false;
  AlbumGapFill? _fill;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  Future<void> _search() async {
    try {
      final fill = await ref.read(albumGapFinderProvider)(
        cancelled: () => !mounted,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _done = done;
            _total = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _fill = fill;
        _finished = true;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _finished = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final fill = _fill;
    final total = _total;
    final songs = fill?.tracks ?? const <Track>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_finished) ...[
            Text(
              total == null
                  ? l10n.albumGapsDownload
                  : l10n.albumGapsSearching(
                      (_done + 1).clamp(1, total == 0 ? 1 : total),
                      total,
                    ),
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            AppProgressIndicator.linear(
              value: total == null || total == 0 ? null : _done / total,
            ),
          ] else if (_error != null)
            Text(
              context.friendlyError(_error!),
              style: theme.textTheme.bodyLarge,
            )
          else if (fill == null)
            Text(l10n.albumGapsNoCatalog, style: theme.textTheme.bodyLarge)
          else ...[
            Text(
              songs.isEmpty
                  ? l10n.albumGapsNone
                  : l10n.albumGapsFound(songs.length, fill.albums),
              style: theme.textTheme.bodyLarge,
            ),
            if (fill.unmatched > 0) ...[
              const SizedBox(height: 4),
              Text(l10n.albumGapsUnmatched(fill.unmatched), style: muted),
            ],
          ],
          const SizedBox(height: 24),
          if (songs.isNotEmpty) ...[
            ExpressiveButton(
              onPressed: () => Navigator.pop(context, songs),
              icon: const Icon(Icons.download),
              child: Text(l10n.albumGapsDownloadCount(songs.length)),
            ),
            const SizedBox(height: 8),
          ],
          ExpressiveButton(
            text: true,
            onPressed: () => Navigator.pop(context),
            child: Text(
              _finished && songs.isEmpty ? l10n.dialogDone : l10n.dialogCancel,
            ),
          ),
        ],
      ),
    );
  }
}
