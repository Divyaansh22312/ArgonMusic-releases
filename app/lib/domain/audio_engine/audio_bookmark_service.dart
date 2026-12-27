import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'audio_bookmark_models.dart';

/// Manages Audio Bookmarks, Chapter Markers, and A-B Loop functionality.
class AudioBookmarkService extends ChangeNotifier {
  static final AudioBookmarkService instance = AudioBookmarkService._internal();
  AudioBookmarkService._internal() {
    _loadBookmarks();
  }

  final List<AudioBookmark> _bookmarks = [];
  AbLoop _currentLoop = const AbLoop(trackId: '');

  List<AudioBookmark> get allBookmarks => List.unmodifiable(_bookmarks);
  AbLoop get currentLoop => _currentLoop;

  List<AudioBookmark> getBookmarksForTrack(String trackId) {
    return _bookmarks.where((b) => b.trackId == trackId).toList()
      ..sort((a, b) => a.positionMs.compareTo(b.positionMs));
  }

  /// Drop a bookmark at current position
  AudioBookmark addBookmark({
    required String trackId,
    required String trackTitle,
    required String artist,
    required int positionMs,
    String note = '',
    bool isChapter = false,
  }) {
    final bookmark = AudioBookmark(
      id: 'bm_${DateTime.now().millisecondsSinceEpoch}_$positionMs',
      trackId: trackId,
      trackTitle: trackTitle,
      artist: artist,
      positionMs: positionMs,
      note: note,
      createdAt: DateTime.now(),
      isChapterMarker: isChapter,
    );
    _bookmarks.add(bookmark);
    _saveBookmarks();
    notifyListeners();
    return bookmark;
  }

  void updateBookmark(AudioBookmark bookmark) {
    final idx = _bookmarks.indexWhere((b) => b.id == bookmark.id);
    if (idx >= 0) {
      _bookmarks[idx] = bookmark;
      _saveBookmarks();
      notifyListeners();
    }
  }

  void deleteBookmark(String bookmarkId) {
    _bookmarks.removeWhere((b) => b.id == bookmarkId);
    _saveBookmarks();
    notifyListeners();
  }

  // --- A-B Loop Controls ---

  void setPointA(String trackId, int positionMs) {
    _currentLoop = AbLoop(
      trackId: trackId,
      pointAMs: positionMs,
      pointBMs: null,
      isActive: false,
    );
    notifyListeners();
  }

  void setPointB(String trackId, int positionMs) {
    if (_currentLoop.pointAMs != null && positionMs > _currentLoop.pointAMs!) {
      _currentLoop = _currentLoop.copyWith(
        trackId: trackId,
        pointBMs: positionMs,
        isActive: true,
      );
      notifyListeners();
    }
  }

  void toggleAbLoop() {
    if (_currentLoop.isReady) {
      _currentLoop = _currentLoop.copyWith(isActive: !_currentLoop.isActive);
      notifyListeners();
    }
  }

  void clearAbLoop() {
    _currentLoop = const AbLoop(trackId: '');
    notifyListeners();
  }

  /// Audio position tick handler for seamless A-B repeating
  void handlePositionTick(int currentMs, void Function(int) seekToMs) {
    if (_currentLoop.isActive && _currentLoop.isReady) {
      final b = _currentLoop.pointBMs!;
      final a = _currentLoop.pointAMs!;
      if (currentMs >= b || currentMs < a - 500) {
        seekToMs(a);
      }
    }
  }

  // --- Export Utilities ---

  /// Exports bookmarks to CSV format
  String exportToCsv({String? trackId}) {
    final list = trackId != null ? getBookmarksForTrack(trackId) : _bookmarks;
    final buffer = StringBuffer();
    buffer.writeln('Track ID,Track Title,Artist,Position (ms),Timestamp,Note,Type');
    for (final b in list) {
      final type = b.isChapterMarker ? 'Chapter' : 'Bookmark';
      final cleanNote = b.note.replaceAll('"', '""');
      buffer.writeln(
        '"${b.trackId}","${b.trackTitle}","${b.artist}",${b.positionMs},"${b.formattedPosition}","$cleanNote","$type"',
      );
    }
    return buffer.toString();
  }

  /// Exports bookmarks to JSON format
  String exportToJson({String? trackId}) {
    final list = trackId != null ? getBookmarksForTrack(trackId) : _bookmarks;
    return const JsonEncoder.withIndent('  ').convert(list.map((b) => b.toJson()).toList());
  }

  /// Exports track chapter bookmarks to CUE Sheet format
  String exportToCueSheet(String trackTitle, String artist, {required String trackId}) {
    final list = getBookmarksForTrack(trackId);
    final buffer = StringBuffer();
    buffer.writeln('TITLE "$trackTitle"');
    buffer.writeln('PERFORMER "$artist"');
    buffer.writeln('FILE "$trackTitle.flac" WAVE');

    int trackIndex = 1;
    for (final b in list) {
      final totalFrames = ((b.positionMs / 1000.0) * 75.0).round();
      final minutes = totalFrames ~/ (60 * 75);
      final seconds = (totalFrames % (60 * 75)) ~/ 75;
      final frames = totalFrames % 75;

      final mm = minutes.toString().padLeft(2, '0');
      final ss = seconds.toString().padLeft(2, '0');
      final ff = frames.toString().padLeft(2, '0');

      buffer.writeln('  TRACK ${trackIndex.toString().padLeft(2, '0')} AUDIO');
      final note = b.note.isNotEmpty ? b.note : (b.isChapterMarker ? 'Chapter $trackIndex' : 'Bookmark $trackIndex');
      buffer.writeln('    TITLE "$note"');
      buffer.writeln('    INDEX 01 $mm:$ss:$ff');
      trackIndex++;
    }
    return buffer.toString();
  }

  Future<File> _getStorageFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/argon_bookmarks.json');
  }

  Future<void> _saveBookmarks() async {
    try {
      final file = await _getStorageFile();
      final data = {
        'bookmarks': _bookmarks.map((b) => b.toJson()).toList(),
      };
      await file.writeAsString(jsonEncode(data));
    } catch (_) {}
  }

  Future<void> _loadBookmarks() async {
    try {
      final file = await _getStorageFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        final list = map['bookmarks'] as List<dynamic>? ?? [];
        _bookmarks.clear();
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            _bookmarks.add(AudioBookmark.fromJson(item));
          }
        }
        notifyListeners();
      }
    } catch (_) {}
  }
}
