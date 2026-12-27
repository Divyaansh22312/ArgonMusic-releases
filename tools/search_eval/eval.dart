import 'dart:convert';
import 'dart:io';
import 'package:argonmusic/domain/models/music_models.dart';
import 'package:argonmusic/domain/search/innertube_search_service.dart';
import 'package:argonmusic/domain/search/search_relevance_ranker.dart';

/// Search Relevance Evaluation Harness (`tools/search_eval`).
/// Run from D:\ArgonMusic\app:
///   dart run --packages=.dart_tool\package_config.json ..\tools\search_eval\eval.dart [--live] [--set golden|heldout|both] [--verbose]
void main(List<String> args) async {
  final setArg = _argValue(args, '--set') ?? 'both';
  final verbose = args.contains('--verbose');
  final live = args.contains('--live');

  final evalDir = _findEvalDir();
  Map<String, dynamic> snapshot = {};
  if (!live) {
    final snapshotFile = File('${evalDir.path}/fixtures/live_snapshot.json');
    if (!snapshotFile.existsSync()) {
      stderr.writeln('Missing ${snapshotFile.path}. Run: node tools/search_eval/fetch_snapshot.mjs or pass --live');
      exit(1);
    }
    snapshot = jsonDecode(snapshotFile.readAsStringSync()) as Map<String, dynamic>;
  }

  final golden = (jsonDecode(File('${evalDir.path}/golden_set.json').readAsStringSync()) as List<dynamic>)
      .cast<Map<String, dynamic>>();
  final heldout = (jsonDecode(File('${evalDir.path}/heldout_set.json').readAsStringSync()) as List<dynamic>)
      .cast<Map<String, dynamic>>();

  bool allOk = true;
  if (setArg == 'golden' || setArg == 'both') {
    final ok = await _evaluateSet(
      'GOLDEN SET (${golden.length} queries)${live ? ' [LIVE]' : ''}',
      golden,
      snapshot,
      live: live,
      verbose: verbose,
    );
    allOk = allOk && ok;
  }
  if (setArg == 'heldout' || setArg == 'both') {
    final ok = await _evaluateSet(
      'HELDOUT SET (${heldout.length} queries)${live ? ' [LIVE]' : ''}',
      heldout,
      snapshot,
      live: live,
      verbose: verbose,
    );
    allOk = allOk && ok;
  }

  if (!allOk) {
    exitCode = 1;
  }
}

String? _argValue(List<String> args, String flag) {
  final idx = args.indexOf(flag);
  if (idx >= 0 && idx + 1 < args.length) return args[idx + 1];
  return null;
}

Directory _findEvalDir() {
  for (final candidate in ['../tools/search_eval', 'tools/search_eval']) {
    final d = Directory(candidate);
    if (d.existsSync()) return d;
  }
  throw StateError('Could not locate tools/search_eval from ${Directory.current.path}');
}

Future<bool> _evaluateSet(
  String label,
  List<Map<String, dynamic>> queries,
  Map<String, dynamic> snapshot, {
  required bool live,
  bool verbose = false,
}) async {
  print('\n============================================================');
  print(label);
  print('============================================================');

  final byTab = <String, ({int total, int top1, int top3})>{};
  int overallTotal = 0;
  int overallTop1 = 0;
  int overallTop3 = 0;
  int topResultTotal = 0;
  int topResultHit = 0;

  for (final q in queries) {
    final id = q['id'] as String;
    final query = q['query'] as String;
    final tab = q['tab'] as String;
    final expTitle = (q['expectedTitleContains'] as String).toLowerCase();
    final expArtist = (q['expectedArtistContains'] as String).toLowerCase();
    final allowTopResult = q['allowTopResult'] as bool? ?? false;

    late final SearchResults results;
    if (live) {
      results = await InnerTubeSearchService.searchAll(query, useCache: false);
    } else {
      final bundle = snapshot[query] as Map<String, dynamic>?;
      if (bundle == null) {
        print('  [MISSING SNAPSHOT] $id: "$query"');
        continue;
      }
      results = InnerTubeSearchService.assembleFromResponses(
        query,
        unfiltered: bundle['unfiltered'] as Map<String, dynamic>?,
        songs: bundle['songs'] as Map<String, dynamic>?,
        videos: bundle['videos'] as Map<String, dynamic>?,
        albums: bundle['albums'] as Map<String, dynamic>?,
        artists: bundle['artists'] as Map<String, dynamic>?,
        playlists: bundle['playlists'] as Map<String, dynamic>?,
        suggestions: bundle['suggestions'] as Map<String, dynamic>?,
      );
    }

    int rankIdx = -1;
    String gotTop = '(empty)';
    if (tab == 'songs') {
      rankIdx = results.tracks.indexWhere((t) =>
          t.title.toLowerCase().contains(expTitle) &&
          t.artistName.toLowerCase().contains(expArtist));
      if (results.tracks.isNotEmpty) {
        gotTop = '${results.tracks.first.title} — ${results.tracks.first.artistName}';
      }
    } else if (tab == 'artists') {
      rankIdx = results.artists.indexWhere((a) => a.name.toLowerCase().contains(expTitle));
      if (results.artists.isNotEmpty) {
        gotTop = '${results.artists.first.name} (${results.artists.first.description ?? ''})';
      }
    } else if (tab == 'albums') {
      rankIdx = results.albums.indexWhere((a) =>
          a.title.toLowerCase().contains(expTitle) &&
          a.artistName.toLowerCase().contains(expArtist));
      if (results.albums.isNotEmpty) {
        gotTop = '${results.albums.first.title} — ${results.albums.first.artistName}';
      }
    } else if (tab == 'videos') {
      rankIdx = results.videos.indexWhere((t) =>
          t.title.toLowerCase().contains(expTitle) &&
          t.artistName.toLowerCase().contains(expArtist));
      if (results.videos.isNotEmpty) {
        gotTop = '${results.videos.first.title} — ${results.videos.first.artistName}';
      }
    }

    final hit1 = rankIdx == 0;
    final hit3 = rankIdx >= 0 && rankIdx < 3;

    overallTotal++;
    if (hit1) overallTop1++;
    if (hit3) overallTop3++;

    final prev = byTab[tab] ?? (total: 0, top1: 0, top3: 0);
    byTab[tab] = (
      total: prev.total + 1,
      top1: prev.top1 + (hit1 ? 1 : 0),
      top3: prev.top3 + (hit3 ? 1 : 0),
    );

    if (allowTopResult) {
      topResultTotal++;
      final top = SearchRelevanceRanker.pickTopResult(query, results);
      bool topOk = false;
      if (top != null) {
        if (q['expectedType'] == 'track' && top.track != null) {
          topOk = top.track!.title.toLowerCase().contains(expTitle) &&
              top.track!.artistName.toLowerCase().contains(expArtist);
        } else if (q['expectedType'] == 'artist' && top.artist != null) {
          topOk = top.artist!.name.toLowerCase().contains(expTitle);
        } else if (q['expectedType'] == 'album' && top.album != null) {
          topOk = top.album!.title.toLowerCase().contains(expTitle) &&
              top.album!.artistName.toLowerCase().contains(expArtist);
        }
      }
      if (topOk) {
        topResultHit++;
      } else {
        final topDesc = top?.track != null
            ? 'Track(${top!.track!.title} - ${top.track!.artistName})'
            : top?.artist != null
                ? 'Artist(${top!.artist!.name})'
                : top?.album != null
                    ? 'Album(${top!.album!.title} - ${top.album!.artistName})'
                    : 'null';
        print('  [TOP_RESULT MISS] $id "$query": got $topDesc, expected ${q['expectedType']}($expTitle / $expArtist)');
      }
    }

    if (!hit1 || verbose) {
      final status = hit1 ? 'OK@1' : (hit3 ? 'MISS@1 (rank ${rankIdx + 1})' : 'MISS@3 (rank ${rankIdx >= 0 ? rankIdx + 1 : -1})');
      print('  [$status] $id [$tab] "$query" -> got: $gotTop | expected: $expTitle / $expArtist');
    }
  }

  print('\n--- Accuracy Per Tab ---');
  for (final e in byTab.entries) {
    final t = e.value;
    final p1 = (t.top1 * 100 / t.total).toStringAsFixed(1);
    final p3 = (t.top3 * 100 / t.total).toStringAsFixed(1);
    print('  ${e.key.padRight(10)}: Top-1 = ${t.top1}/${t.total} ($p1%) | Top-3 = ${t.top3}/${t.total} ($p3%)');
  }
  if (topResultTotal > 0) {
    final pt = (topResultHit * 100 / topResultTotal).toStringAsFixed(1);
    print('  ${'top_result'.padRight(10)}: Top-1 = $topResultHit/$topResultTotal ($pt%)');
  }
  final o1 = overallTotal > 0 ? (overallTop1 * 100 / overallTotal) : 0.0;
  final o3 = overallTotal > 0 ? (overallTop3 * 100 / overallTotal) : 0.0;
  print('  ${'OVERALL'.padRight(10)}: Top-1 = $overallTop1/$overallTotal (${o1.toStringAsFixed(1)}%) | Top-3 = $overallTop3/$overallTotal (${o3.toStringAsFixed(1)}%)');

  return o1 >= 90.0 && o3 >= 98.0;
}
