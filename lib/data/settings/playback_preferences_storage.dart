import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'playback_preferences_storage.g.dart';

const _defaultSpeedKey = 'playback_pref_default_speed';
const _autoPlayNextKey = 'playback_pref_auto_play_next';
const _autoMarkWatchedKey = 'playback_pref_auto_mark_watched';
const _preferredResolutionKey = 'playback_pref_resolution';
const _preferredSubtitleLangKey = 'playback_pref_subtitle_lang';
const _preferredCodecKey = 'playback_pref_codec';
const _preferredSubgroupKeyPrefix = 'playback_pref_subgroup_';

/// Persisted playback and media-source selection preferences backed by
/// [SharedPreferences].
class PlaybackPreferencesStorage {
  PlaybackPreferencesStorage(this._prefs);

  final SharedPreferences _prefs;

  static const Set<String> validResolutions = {
    '2160p',
    '1080p',
    '720p',
    'auto',
  };

  static const Set<String> validSubtitleLangs = {'any', 'chs', 'cht'};

  static const Set<String> validCodecs = {'any', 'avc', 'hevc'};

  /// Default playback speed multiplier (defaults to `1.0`).
  double get defaultSpeed {
    final raw = _prefs.get(_defaultSpeedKey);
    if (raw is num) {
      final value = raw.toDouble();
      if (value.isFinite && value > 0) return value;
    }
    return 1.0;
  }

  double getDefaultSpeed() => defaultSpeed;

  Future<void> setDefaultSpeed(double speed) async {
    if (!speed.isFinite || speed <= 0) {
      throw ArgumentError.value(
        speed,
        'speed',
        'Default speed must be finite and > 0',
      );
    }
    await _prefs.setDouble(_defaultSpeedKey, speed);
  }

  /// Whether to automatically play the next episode when the current one ends
  /// (defaults to `true`).
  bool get autoPlayNext {
    final raw = _prefs.get(_autoPlayNextKey);
    return raw is bool ? raw : true;
  }

  bool getAutoPlayNext() => autoPlayNext;

  Future<void> setAutoPlayNext(bool enabled) async {
    await _prefs.setBool(_autoPlayNextKey, enabled);
  }

  /// Whether reaching 85% playback progress automatically marks the episode as
  /// watched on Bangumi (defaults to `true`).
  bool get autoMarkWatched {
    final raw = _prefs.get(_autoMarkWatchedKey);
    return raw is bool ? raw : true;
  }

  bool getAutoMarkWatched() => autoMarkWatched;

  Future<void> setAutoMarkWatched(bool enabled) async {
    await _prefs.setBool(_autoMarkWatchedKey, enabled);
  }

  /// Preferred video resolution (`'2160p'`, `'1080p'`, `'720p'`, or `'auto'`;
  /// defaults to `'1080p'`).
  String get preferredResolution {
    final raw = _prefs.get(_preferredResolutionKey);
    if (raw is String) {
      final normalized = raw.trim().toLowerCase();
      if (validResolutions.contains(normalized)) return normalized;
    }
    return '1080p';
  }

  String getPreferredResolution() => preferredResolution;

  Future<void> setPreferredResolution(String resolution) async {
    final normalized = resolution.trim().toLowerCase();
    if (!validResolutions.contains(normalized)) {
      throw ArgumentError.value(
        resolution,
        'resolution',
        'Must be one of $validResolutions',
      );
    }
    await _prefs.setString(_preferredResolutionKey, normalized);
  }

  /// Preferred subtitle language (`'any'`, `'chs'`, or `'cht'`; defaults to
  /// `'any'`).
  String get preferredSubtitleLang {
    final raw = _prefs.get(_preferredSubtitleLangKey);
    if (raw is String) {
      final normalized = raw.trim().toLowerCase();
      if (validSubtitleLangs.contains(normalized)) return normalized;
    }
    return 'any';
  }

  String getPreferredSubtitleLang() => preferredSubtitleLang;

  Future<void> setPreferredSubtitleLang(String lang) async {
    final normalized = lang.trim().toLowerCase();
    if (!validSubtitleLangs.contains(normalized)) {
      throw ArgumentError.value(
        lang,
        'lang',
        'Must be one of $validSubtitleLangs',
      );
    }
    await _prefs.setString(_preferredSubtitleLangKey, normalized);
  }

  /// Preferred video codec (`'any'`, `'avc'`, or `'hevc'`; defaults to
  /// `'any'`).
  String get preferredCodec {
    final raw = _prefs.get(_preferredCodecKey);
    if (raw is String) {
      final normalized = raw.trim().toLowerCase();
      if (validCodecs.contains(normalized)) return normalized;
    }
    return 'any';
  }

  String getPreferredCodec() => preferredCodec;

  Future<void> setPreferredCodec(String codec) async {
    final normalized = codec.trim().toLowerCase();
    if (!validCodecs.contains(normalized)) {
      throw ArgumentError.value(codec, 'codec', 'Must be one of $validCodecs');
    }
    await _prefs.setString(_preferredCodecKey, normalized);
  }

  /// Returns the remembered preferred fansub/subgroup name for [subjectId], or
  /// `null` if none has been saved.
  String? getPreferredSubgroup(int subjectId) {
    final raw = _prefs.get('$_preferredSubgroupKeyPrefix$subjectId');
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }

  /// Saves or clears (when `null` or blank) the preferred fansub/subgroup name
  /// for [subjectId].
  Future<void> setPreferredSubgroup(int subjectId, String? subgroup) async {
    final key = '$_preferredSubgroupKeyPrefix$subjectId';
    final trimmed = subgroup?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, trimmed);
    }
  }
}

@riverpod
Future<PlaybackPreferencesStorage> playbackPreferencesStorage(Ref ref) async {
  final prefs = await SharedPreferences.getInstance();
  return PlaybackPreferencesStorage(prefs);
}
