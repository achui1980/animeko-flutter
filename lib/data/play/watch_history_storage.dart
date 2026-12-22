import 'dart:convert';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'watch_history_storage.g.dart';

/// Immutable record of the user's most recent playback state for a Bangumi
/// subject, persisted locally in [WatchHistoryStorage].
class WatchHistoryEntry {
  const WatchHistoryEntry({
    required this.subjectId,
    required this.subjectName,
    this.imageUrl,
    required this.episodeTitle,
    required this.sourceId,
    this.bangumiEpisodeId,
    required this.positionMs,
    required this.durationMs,
    required this.updatedAtMillis,
  });

  factory WatchHistoryEntry.fromJson(Map<String, dynamic> json) {
    return WatchHistoryEntry(
      subjectId: (json['subjectId'] as num).toInt(),
      subjectName: json['subjectName'] as String? ?? '',
      imageUrl: json['imageUrl'] as String?,
      episodeTitle: json['episodeTitle'] as String? ?? '',
      sourceId: json['sourceId'] as String? ?? '',
      bangumiEpisodeId: (json['bangumiEpisodeId'] as num?)?.toInt(),
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      updatedAtMillis: (json['updatedAtMillis'] as num?)?.toInt() ?? 0,
    );
  }

  final int subjectId;
  final String subjectName;
  final String? imageUrl;
  final String episodeTitle;
  final String sourceId;
  final int? bangumiEpisodeId;
  final int positionMs;
  final int durationMs;
  final int updatedAtMillis;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'subjectId': subjectId,
      'subjectName': subjectName,
      'imageUrl': imageUrl,
      'episodeTitle': episodeTitle,
      'sourceId': sourceId,
      'bangumiEpisodeId': bangumiEpisodeId,
      'positionMs': positionMs,
      'durationMs': durationMs,
      'updatedAtMillis': updatedAtMillis,
    };
  }

  WatchHistoryEntry copyWith({
    int? subjectId,
    String? subjectName,
    String? imageUrl,
    bool clearImageUrl = false,
    String? episodeTitle,
    String? sourceId,
    int? bangumiEpisodeId,
    bool clearBangumiEpisodeId = false,
    int? positionMs,
    int? durationMs,
    int? updatedAtMillis,
  }) {
    return WatchHistoryEntry(
      subjectId: subjectId ?? this.subjectId,
      subjectName: subjectName ?? this.subjectName,
      imageUrl: clearImageUrl ? null : (imageUrl ?? this.imageUrl),
      episodeTitle: episodeTitle ?? this.episodeTitle,
      sourceId: sourceId ?? this.sourceId,
      bangumiEpisodeId: clearBangumiEpisodeId
          ? null
          : (bangumiEpisodeId ?? this.bangumiEpisodeId),
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      updatedAtMillis: updatedAtMillis ?? this.updatedAtMillis,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is WatchHistoryEntry &&
            other.subjectId == subjectId &&
            other.subjectName == subjectName &&
            other.imageUrl == imageUrl &&
            other.episodeTitle == episodeTitle &&
            other.sourceId == sourceId &&
            other.bangumiEpisodeId == bangumiEpisodeId &&
            other.positionMs == positionMs &&
            other.durationMs == durationMs &&
            other.updatedAtMillis == updatedAtMillis;
  }

  @override
  int get hashCode => Object.hash(
    subjectId,
    subjectName,
    imageUrl,
    episodeTitle,
    sourceId,
    bangumiEpisodeId,
    positionMs,
    durationMs,
    updatedAtMillis,
  );
}

/// SharedPreferences-backed JSON list storing up to [maxEntries] recently
/// watched subjects, deduplicated by `subjectId` with the latest at index 0.
class WatchHistoryStorage {
  WatchHistoryStorage(this._prefs);

  static const String storageKey = 'watch_history_v1';
  static const int maxEntries = 100;

  final SharedPreferences _prefs;

  Future<List<WatchHistoryEntry>> getAll() async {
    final raw = _prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const [];
      }
      final entries = <WatchHistoryEntry>[];
      for (final item in decoded) {
        if (item is Map) {
          try {
            entries.add(
              WatchHistoryEntry.fromJson(Map<String, dynamic>.from(item)),
            );
          } catch (_) {
            // Skip malformed individual records rather than dropping history.
          }
        }
      }
      return entries;
    } catch (_) {
      return const [];
    }
  }

  Future<void> upsert(WatchHistoryEntry entry) async {
    final existing = List<WatchHistoryEntry>.of(await getAll());
    String? preservedImageUrl;
    if (entry.imageUrl == null || entry.imageUrl!.isEmpty) {
      for (final item in existing) {
        if (item.subjectId == entry.subjectId &&
            item.imageUrl != null &&
            item.imageUrl!.isNotEmpty) {
          preservedImageUrl = item.imageUrl;
          break;
        }
      }
    }
    final merged = preservedImageUrl != null
        ? entry.copyWith(imageUrl: preservedImageUrl)
        : entry;
    existing.removeWhere((item) => item.subjectId == entry.subjectId);
    existing.insert(0, merged);
    final capped = existing.length > maxEntries
        ? existing.sublist(0, maxEntries)
        : existing;
    await _save(capped);
  }

  /// Updates [imageUrl] for [subjectId] in place without changing list order,
  /// playback progress, or [WatchHistoryEntry.updatedAtMillis].
  Future<bool> updateImageUrl(int subjectId, String imageUrl) async {
    if (imageUrl.isEmpty) return false;
    final existing = List<WatchHistoryEntry>.of(await getAll());
    final index = existing.indexWhere((item) => item.subjectId == subjectId);
    if (index < 0) return false;
    if (existing[index].imageUrl == imageUrl) return false;
    existing[index] = existing[index].copyWith(imageUrl: imageUrl);
    await _save(existing);
    return true;
  }

  Future<void> remove(int subjectId) async {
    final existing = List<WatchHistoryEntry>.of(await getAll());
    existing.removeWhere((item) => item.subjectId == subjectId);
    await _save(existing);
  }

  Future<void> clear() async {
    await _prefs.remove(storageKey);
  }

  Future<void> _save(List<WatchHistoryEntry> entries) async {
    final encoded = jsonEncode(entries.map((e) => e.toJson()).toList());
    await _prefs.setString(storageKey, encoded);
  }
}

@riverpod
Future<WatchHistoryStorage> watchHistoryStorage(Ref ref) async {
  final prefs = await SharedPreferences.getInstance();
  return WatchHistoryStorage(prefs);
}
