import 'dart:async';
import 'dart:collection';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/subject/subject_api.dart';

part 'schedule_subject_score.g.dart';

/// Maximum concurrent `/v2/subjects/{id}` requests allowed while resolving
/// schedule card score badges, preventing N+1 request bursts when scrolling
/// or switching tabs.
const maxScheduleScoreConcurrency = 4;

String? formatScheduleSubjectScore(String? score) {
  final trimmed = score?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;

  final value = double.tryParse(trimmed);
  if (value == null || !value.isFinite || value <= 0) return null;

  return value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
}

class _AsyncSemaphore {
  _AsyncSemaphore(this.maxConcurrent) : assert(maxConcurrent > 0);

  final int maxConcurrent;
  int _active = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() action) async {
    if (_active >= maxConcurrent) {
      final waiter = Completer<void>();
      _waiters.addLast(waiter);
      await waiter.future;
    } else {
      _active++;
    }
    try {
      return await action();
    } finally {
      if (_waiters.isNotEmpty) {
        _waiters.removeFirst().complete();
      } else {
        _active--;
      }
    }
  }
}

/// Container-scoped in-memory score cache + concurrency limiter shared by all
/// [scheduleSubjectScoreProvider] family entries.
class ScheduleScoreCache {
  ScheduleScoreCache(
    this._api, {
    int maxConcurrency = maxScheduleScoreConcurrency,
  }) : _semaphore = _AsyncSemaphore(maxConcurrency);

  final SubjectApi _api;
  final _AsyncSemaphore _semaphore;
  final Map<int, String?> _cache = {};
  final Map<int, Future<String?>> _inFlight = {};

  bool contains(int subjectId) => _cache.containsKey(subjectId);

  String? peek(int subjectId) => _cache[subjectId];

  void clear() {
    _cache.clear();
  }

  Future<String?> getOrFetch(int subjectId) {
    if (_cache.containsKey(subjectId)) {
      return Future<String?>.value(_cache[subjectId]);
    }
    final existing = _inFlight[subjectId];
    if (existing != null) {
      return existing;
    }

    final future = _fetchAndCache(subjectId);
    _inFlight[subjectId] = future;
    future.whenComplete(() {
      if (identical(_inFlight[subjectId], future)) {
        _inFlight.remove(subjectId);
      }
    });
    return future;
  }

  Future<String?> _fetchAndCache(int subjectId) async {
    try {
      final detail = await _semaphore.run(() => _api.getSubject(subjectId));
      final formatted = formatScheduleSubjectScore(detail.score);
      _cache[subjectId] = formatted;
      return formatted;
    } catch (_) {
      return null;
    }
  }
}

@Riverpod(keepAlive: true)
ScheduleScoreCache scheduleScoreCache(Ref ref) {
  return ScheduleScoreCache(ref.watch(subjectApiProvider));
}

@Riverpod(keepAlive: true)
Future<String?> scheduleSubjectScore(Ref ref, int subjectId) async {
  return ref.watch(scheduleScoreCacheProvider).getOrFetch(subjectId);
}
