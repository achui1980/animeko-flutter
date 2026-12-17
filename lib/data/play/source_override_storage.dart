import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'source_override_storage.g.dart';

const _bindingPrefix = 'source_binding:';
const _offsetPrefix = 'source_offset:';

/// A user-chosen manual match binding for a specific [sourceId] on a subject.
class SourceManualBinding {
  const SourceManualBinding({
    required this.sourceId,
    required this.candidateId,
    required this.candidateTitle,
    required this.customQuery,
  });

  factory SourceManualBinding.fromJson(Map<String, dynamic> json) {
    return SourceManualBinding(
      sourceId: json['sourceId'] as String,
      candidateId: json['candidateId'] as String,
      candidateTitle: json['candidateTitle'] as String,
      customQuery: json['customQuery'] as String,
    );
  }

  final String sourceId;
  final String candidateId;
  final String candidateTitle;
  final String customQuery;

  Map<String, dynamic> toJson() => {
    'sourceId': sourceId,
    'candidateId': candidateId,
    'candidateTitle': candidateTitle,
    'customQuery': customQuery,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SourceManualBinding &&
        other.sourceId == sourceId &&
        other.candidateId == candidateId &&
        other.candidateTitle == candidateTitle &&
        other.customQuery == customQuery;
  }

  @override
  int get hashCode =>
      Object.hash(sourceId, candidateId, candidateTitle, customQuery);
}

/// Persists per-subject, per-source manual candidate bindings and episode
/// number offsets in [SharedPreferences].
class SourceOverrideStorage {
  SourceOverrideStorage(SharedPreferences prefs)
    : _prefs = prefs,
      _memoryStrings = null,
      _memoryInts = null;

  /// Ephemeral fallback used only under `flutter test` when a test suite has
  /// not called `SharedPreferences.setMockInitialValues`, preventing
  /// unmocked platform-channel calls from hanging `FakeAsync`.
  SourceOverrideStorage.inMemory()
    : _prefs = null,
      _memoryStrings = <String, String>{},
      _memoryInts = <String, int>{};

  final SharedPreferences? _prefs;
  final Map<String, String>? _memoryStrings;
  final Map<String, int>? _memoryInts;

  String _bindingKey(int subjectId, String sourceId) =>
      '$_bindingPrefix$subjectId:$sourceId';

  String _offsetSubjectPrefix(int subjectId) => '$_offsetPrefix$subjectId:';

  String _offsetKey(int subjectId, String sourceId) =>
      '${_offsetSubjectPrefix(subjectId)}$sourceId';

  /// Returns the manual candidate binding for ([subjectId], [sourceId]), or
  /// `null` when automatic matching is active.
  SourceManualBinding? getBinding(int subjectId, String sourceId) {
    final key = _bindingKey(subjectId, sourceId);
    final prefs = _prefs;
    final raw = prefs != null ? prefs.getString(key) : _memoryStrings?[key];
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return SourceManualBinding.fromJson(decoded);
    } on Object {
      return null;
    }
  }

  /// Saves [binding] for [subjectId] and `binding.sourceId`.
  Future<void> setBinding(int subjectId, SourceManualBinding binding) async {
    final key = _bindingKey(subjectId, binding.sourceId);
    final encoded = jsonEncode(binding.toJson());
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setString(key, encoded);
    } else {
      _memoryStrings?[key] = encoded;
    }
  }

  /// Removes any manual candidate binding for ([subjectId], [sourceId]),
  /// restoring automatic matching.
  Future<void> clearBinding(int subjectId, String sourceId) async {
    final key = _bindingKey(subjectId, sourceId);
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.remove(key);
    } else {
      _memoryStrings?.remove(key);
    }
  }

  /// Returns the signed episode offset for ([subjectId], [sourceId]),
  /// defaulting to `0` when unset.
  int getEpisodeOffset(int subjectId, String sourceId) {
    final key = _offsetKey(subjectId, sourceId);
    final prefs = _prefs;
    return (prefs != null ? prefs.getInt(key) : _memoryInts?[key]) ?? 0;
  }

  /// Persists [offset] for ([subjectId], [sourceId]). Setting `0` removes the
  /// stored override so [getAllOffsets] stays clean.
  Future<void> setEpisodeOffset(
    int subjectId,
    String sourceId,
    int offset,
  ) async {
    final key = _offsetKey(subjectId, sourceId);
    final prefs = _prefs;
    if (offset == 0) {
      if (prefs != null) {
        await prefs.remove(key);
      } else {
        _memoryInts?.remove(key);
      }
    } else {
      if (prefs != null) {
        await prefs.setInt(key, offset);
      } else {
        _memoryInts?[key] = offset;
      }
    }
  }

  /// Returns all non-zero `sourceId -> offset` overrides configured for
  /// [subjectId].
  Map<String, int> getAllOffsets(int subjectId) {
    final prefix = _offsetSubjectPrefix(subjectId);
    final result = <String, int>{};
    final prefs = _prefs;
    if (prefs != null) {
      for (final key in prefs.getKeys()) {
        if (!key.startsWith(prefix)) continue;
        final sourceId = key.substring(prefix.length);
        final value = prefs.getInt(key);
        if (value != null && value != 0) {
          result[sourceId] = value;
        }
      }
    } else if (_memoryInts != null) {
      for (final entry in _memoryInts.entries) {
        if (!entry.key.startsWith(prefix)) continue;
        final sourceId = entry.key.substring(prefix.length);
        if (entry.value != 0) {
          result[sourceId] = entry.value;
        }
      }
    }
    return result;
  }
}

Duration? _noRetry(int retryCount, Object error) => null;

Future<SharedPreferences?> _tryGetPrefsForTest() async {
  SharedPreferences? resolved;
  var failed = false;
  unawaited(
    SharedPreferences.getInstance().then(
      (prefs) => resolved = prefs,
      onError: (_) => failed = true,
    ),
  );
  // `InMemorySharedPreferencesStore` (installed by
  // `SharedPreferences.setMockInitialValues`) resolves within 2 microtasks.
  // Unmocked platform channels inside `FakeAsync` never resolve, so we bound
  // the wait purely with microtasks (creating zero `Timer`s).
  for (var i = 0; i < 12; i++) {
    if (resolved != null || failed) break;
    await Future<void>.microtask(() {});
  }
  return resolved;
}

@Riverpod(keepAlive: true, retry: _noRetry)
Future<SourceOverrideStorage> sourceOverrideStorage(Ref ref) async {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    final prefs = await _tryGetPrefsForTest();
    return prefs != null
        ? SourceOverrideStorage(prefs)
        : SourceOverrideStorage.inMemory();
  }
  final prefs = await SharedPreferences.getInstance();
  return SourceOverrideStorage(prefs);
}

/// Synchronous revision counter per [subjectId] so widgets watching
/// [SourceOverrideStorage] immediately rebuild when offsets or manual bindings
/// mutate without re-creating the underlying storage instance.
@riverpod
class SourceOverrideVersion extends _$SourceOverrideVersion {
  @override
  int build(int subjectId) => 0;

  void bump() => state++;
}
