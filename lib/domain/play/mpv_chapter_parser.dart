// lib/domain/play/mpv_chapter_parser.dart
import 'dart:convert';

import 'package:animeko_flutter/domain/play/skip_segment.dart';

final RegExp _openingPattern = RegExp(
  r'(?:^|\b)(op|opening|intro)(?:\b|\d|$)|片头|片頭|オープニング',
  caseSensitive: false,
);

final RegExp _endingPattern = RegExp(
  r'(?:^|\b)(ed|ending|outro|credits)(?:\b|\d|$)|片尾|エンディング',
  caseSensitive: false,
);

final RegExp _previewOrSponsorPattern = RegExp(
  r'(?:^|\b)(preview|next\s*ep(?:isode)?|pv|sponsor)(?:\b|$)|预告|預告|次回|下集|赞助|贊助|提供',
  caseSensitive: false,
);

final RegExp _recapPattern = RegExp(
  r'(?:^|\b)(recap|previously)(?:\b|$)|前情|回顾|回顧|あらすじ',
  caseSensitive: false,
);

const Duration _minChapterLength = Duration(seconds: 5);

List<ParsedMpvChapter> parseMpvChapterList(
  dynamic rawChapters, {
  required Duration duration,
}) {
  if (rawChapters == null || duration <= Duration.zero) {
    return const [];
  }

  List<dynamic>? decodedList;
  if (rawChapters is String) {
    final trimmed = rawChapters.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is List) {
        decodedList = decoded;
      }
    } catch (_) {
      return const [];
    }
  } else if (rawChapters is List) {
    decodedList = rawChapters;
  }

  if (decodedList == null || decodedList.isEmpty) {
    return const [];
  }

  final rawEntries = <({String title, Duration start})>[];
  for (final item in decodedList) {
    if (item is! Map) continue;
    final timeRaw = item['time'];
    final seconds = switch (timeRaw) {
      num() => timeRaw.toDouble(),
      String() => double.tryParse(timeRaw),
      _ => null,
    };
    if (seconds == null || !seconds.isFinite || seconds < 0) continue;
    final start = Duration(milliseconds: (seconds * 1000).round());
    if (start >= duration) continue;
    final title = (item['title']?.toString() ?? '').trim();
    rawEntries.add((title: title, start: start));
  }

  if (rawEntries.isEmpty) return const [];
  rawEntries.sort((a, b) => a.start.compareTo(b.start));

  final result = <ParsedMpvChapter>[];
  for (var i = 0; i < rawEntries.length; i++) {
    final current = rawEntries[i];
    final nextStart = i + 1 < rawEntries.length
        ? rawEntries[i + 1].start
        : duration;
    final end = nextStart > duration ? duration : nextStart;
    if (end <= current.start || end - current.start < _minChapterLength) {
      continue;
    }
    result.add(
      ParsedMpvChapter(
        index: result.length,
        title: current.title,
        start: current.start,
        end: end,
        kind: classifyMpvChapterTitle(current.title),
      ),
    );
  }
  return result;
}

MpvChapterKind classifyMpvChapterTitle(String title) {
  final normalized = title.trim();
  if (normalized.isEmpty) return MpvChapterKind.story;
  if (_previewOrSponsorPattern.hasMatch(normalized)) {
    return MpvChapterKind.previewOrSponsor;
  }
  if (_recapPattern.hasMatch(normalized)) {
    return MpvChapterKind.recap;
  }
  if (_openingPattern.hasMatch(normalized)) {
    return MpvChapterKind.opening;
  }
  if (_endingPattern.hasMatch(normalized)) {
    return MpvChapterKind.ending;
  }
  return MpvChapterKind.story;
}
