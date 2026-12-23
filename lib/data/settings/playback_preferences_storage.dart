import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'playback_preferences_storage.g.dart';

const _defaultSpeedKey = 'playback_pref_default_speed';
const _autoPlayNextKey = 'playback_pref_auto_play_next';
const _autoSkipOpKey = 'playback_pref_auto_skip_op';
const _autoSkipEdKey = 'playback_pref_auto_skip_ed';
const _subjectOpSpanPrefix = 'playback_pref_op_span_';
const _autoMarkWatchedKey = 'playback_pref_auto_mark_watched';
const _preferredResolutionKey = 'playback_pref_resolution';
const _preferredSubtitleLangKey = 'playback_pref_subtitle_lang';
const _preferredCodecKey = 'playback_pref_codec';
const _preferredSubgroupKeyPrefix = 'playback_pref_subgroup_';
const _anime4kPresetKey = 'playback_pref_anime4k_preset';
const _subFontSizeKey = 'playback_pref_sub_font_size';
const _subBorderSizeKey = 'playback_pref_sub_border_size';
const _subVerticalPosKey = 'playback_pref_sub_vertical_pos';
const _subColorArgbKey = 'playback_pref_sub_color_argb';
const _subBgOpacityKey = 'playback_pref_sub_bg_opacity';
const _subOverrideAssKey = 'playback_pref_sub_override_ass';

/// Real-time Anime4K GLSL upscaling preset tiers.
enum Anime4kPreset {
  off(label: '关闭', shortLabel: '关闭', description: '原始画面输出，不启用超分着色器'),
  lite(
    label: '轻量（低功耗）',
    shortLabel: '轻量',
    description: 'Clamp + Restore S + Upscale S，适合笔记本省电或低配设备',
  ),
  balanced(
    label: '均衡（推荐）',
    shortLabel: '均衡',
    description: 'Clamp + Restore M + Upscale M，画质与功耗平衡',
  ),
  hq(
    label: '高画质（桌面独显 / M系芯片）',
    shortLabel: '高画质',
    description: 'Mode A (HQ)：Clamp + Restore VL + Upscale VL + AutoDownscale',
  );

  const Anime4kPreset({
    required this.label,
    required this.shortLabel,
    required this.description,
  });

  final String label;
  final String shortLabel;
  final String description;
}

/// Immutable user preferences for subtitle rendering in libmpv.
class SubtitleStylePreferences {
  const SubtitleStylePreferences({
    this.fontSize = 48,
    this.borderSize = 2.5,
    this.verticalPosition = 100,
    this.colorArgb = whiteArgb,
    this.backgroundOpacity = 0.0,
    this.overrideAss = false,
  });

  static const int minFontSize = 32;
  static const int maxFontSize = 72;
  static const double minBorderSize = 0.0;
  static const double maxBorderSize = 5.0;
  static const int minVerticalPosition = 70;
  static const int maxVerticalPosition = 105;
  static const double minBackgroundOpacity = 0.0;
  static const double maxBackgroundOpacity = 0.85;

  static const int whiteArgb = 0xFFFFFFFF;
  static const int warmYellowArgb = 0xFFFFE066;
  static const int softCyanArgb = 0xFF80E5FF;
  static const int paleGreenArgb = 0xFFB2F2BB;

  static const defaults = SubtitleStylePreferences();

  final int fontSize;
  final double borderSize;
  final int verticalPosition;
  final int colorArgb;
  final double backgroundOpacity;
  final bool overrideAss;

  SubtitleStylePreferences copyWith({
    int? fontSize,
    double? borderSize,
    int? verticalPosition,
    int? colorArgb,
    double? backgroundOpacity,
    bool? overrideAss,
  }) {
    return SubtitleStylePreferences(
      fontSize: fontSize ?? this.fontSize,
      borderSize: borderSize ?? this.borderSize,
      verticalPosition: verticalPosition ?? this.verticalPosition,
      colorArgb: colorArgb ?? this.colorArgb,
      backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
      overrideAss: overrideAss ?? this.overrideAss,
    );
  }

  Map<String, String> toMpvProperties() {
    final normalizedArgb = colorArgb & 0xFFFFFFFF;
    final alphaHex = (backgroundOpacity.clamp(0.0, 1.0) * 255)
        .round()
        .toRadixString(16)
        .padLeft(2, '0')
        .toUpperCase();
    return {
      'sub-font-size': '$fontSize',
      'sub-border-size': borderSize.toStringAsFixed(1),
      'sub-pos': '$verticalPosition',
      'sub-color':
          '#${normalizedArgb.toRadixString(16).padLeft(8, '0').toUpperCase()}',
      'sub-border-color': '#FF000000',
      'sub-back-color': '#${alphaHex}000000',
      'sub-ass-override': overrideAss ? 'force' : 'yes',
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SubtitleStylePreferences &&
        other.fontSize == fontSize &&
        other.borderSize == borderSize &&
        other.verticalPosition == verticalPosition &&
        (other.colorArgb & 0xFFFFFFFF) == (colorArgb & 0xFFFFFFFF) &&
        other.backgroundOpacity == backgroundOpacity &&
        other.overrideAss == overrideAss;
  }

  @override
  int get hashCode => Object.hash(
    fontSize,
    borderSize,
    verticalPosition,
    colorArgb & 0xFFFFFFFF,
    backgroundOpacity,
    overrideAss,
  );
}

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

  /// Whether to automatically skip detected opening (OP) segments
  /// (defaults to `false`).
  bool get autoSkipOp => getAutoSkipOp();

  bool getAutoSkipOp() {
    final raw = _prefs.get(_autoSkipOpKey);
    return raw is bool ? raw : false;
  }

  Future<void> setAutoSkipOp(bool enabled) async {
    await _prefs.setBool(_autoSkipOpKey, enabled);
  }

  /// Whether to automatically skip detected ending (ED) segments while
  /// preserving post-credits C-Part scenes (defaults to `false`).
  bool get autoSkipEd => getAutoSkipEd();

  bool getAutoSkipEd() {
    final raw = _prefs.get(_autoSkipEdKey);
    return raw is bool ? raw : false;
  }

  Future<void> setAutoSkipEd(bool enabled) async {
    await _prefs.setBool(_autoSkipEdKey, enabled);
  }

  /// Returns the remembered OP duration in seconds for [subjectId] (defaults to
  /// `85`, clamped to `30..180`).
  int getSubjectOpSpanSec(int subjectId) {
    final raw = _prefs.get('$_subjectOpSpanPrefix$subjectId');
    if (raw is int) return raw.clamp(30, 180);
    return 85;
  }

  /// Persists the OP duration in seconds for [subjectId] (clamped to `30..180`).
  Future<void> setSubjectOpSpanSec(int subjectId, int seconds) async {
    await _prefs.setInt(
      '$_subjectOpSpanPrefix$subjectId',
      seconds.clamp(30, 180),
    );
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

  /// Default Anime4K real-time upscaling preset (defaults to
  /// [Anime4kPreset.off]).
  Anime4kPreset get anime4kPreset => getAnime4kPreset();

  Anime4kPreset getAnime4kPreset() {
    final raw = _prefs.get(_anime4kPresetKey);
    if (raw is String) {
      final normalized = raw.trim().toLowerCase();
      for (final preset in Anime4kPreset.values) {
        if (preset.name.toLowerCase() == normalized) {
          return preset;
        }
      }
    }
    return Anime4kPreset.off;
  }

  Future<void> setAnime4kPreset(Anime4kPreset preset) async {
    await _prefs.setString(_anime4kPresetKey, preset.name);
  }

  /// Persisted subtitle styling preferences (defaults to
  /// [SubtitleStylePreferences.defaults]).
  SubtitleStylePreferences get subtitleStyle => getSubtitleStyle();

  SubtitleStylePreferences getSubtitleStyle() {
    final rawFontSize = _prefs.get(_subFontSizeKey);
    final int fontSize = rawFontSize is num && rawFontSize.isFinite
        ? rawFontSize.round().clamp(
            SubtitleStylePreferences.minFontSize,
            SubtitleStylePreferences.maxFontSize,
          )
        : SubtitleStylePreferences.defaults.fontSize;

    final rawBorderSize = _prefs.get(_subBorderSizeKey);
    final double borderSize = rawBorderSize is num && rawBorderSize.isFinite
        ? rawBorderSize.toDouble().clamp(
            SubtitleStylePreferences.minBorderSize,
            SubtitleStylePreferences.maxBorderSize,
          )
        : SubtitleStylePreferences.defaults.borderSize;

    final rawVerticalPos = _prefs.get(_subVerticalPosKey);
    final int verticalPosition =
        rawVerticalPos is num && rawVerticalPos.isFinite
        ? rawVerticalPos.round().clamp(
            SubtitleStylePreferences.minVerticalPosition,
            SubtitleStylePreferences.maxVerticalPosition,
          )
        : SubtitleStylePreferences.defaults.verticalPosition;

    final rawColorArgb = _prefs.get(_subColorArgbKey);
    final int colorArgb = rawColorArgb is int
        ? (rawColorArgb & 0xFFFFFFFF)
        : SubtitleStylePreferences.defaults.colorArgb;

    final rawBgOpacity = _prefs.get(_subBgOpacityKey);
    final double backgroundOpacity =
        rawBgOpacity is num && rawBgOpacity.isFinite
        ? rawBgOpacity.toDouble().clamp(
            SubtitleStylePreferences.minBackgroundOpacity,
            SubtitleStylePreferences.maxBackgroundOpacity,
          )
        : SubtitleStylePreferences.defaults.backgroundOpacity;

    final rawOverrideAss = _prefs.get(_subOverrideAssKey);
    final bool overrideAss = rawOverrideAss is bool
        ? rawOverrideAss
        : SubtitleStylePreferences.defaults.overrideAss;

    return SubtitleStylePreferences(
      fontSize: fontSize,
      borderSize: borderSize,
      verticalPosition: verticalPosition,
      colorArgb: colorArgb,
      backgroundOpacity: backgroundOpacity,
      overrideAss: overrideAss,
    );
  }

  Future<void> setSubtitleStyle(SubtitleStylePreferences style) async {
    final clampedFontSize = style.fontSize.clamp(
      SubtitleStylePreferences.minFontSize,
      SubtitleStylePreferences.maxFontSize,
    );
    final clampedBorderSize = style.borderSize.clamp(
      SubtitleStylePreferences.minBorderSize,
      SubtitleStylePreferences.maxBorderSize,
    );
    final clampedVerticalPos = style.verticalPosition.clamp(
      SubtitleStylePreferences.minVerticalPosition,
      SubtitleStylePreferences.maxVerticalPosition,
    );
    final normalizedColorArgb = style.colorArgb & 0xFFFFFFFF;
    final clampedBgOpacity = style.backgroundOpacity.clamp(
      SubtitleStylePreferences.minBackgroundOpacity,
      SubtitleStylePreferences.maxBackgroundOpacity,
    );

    await _prefs.setInt(_subFontSizeKey, clampedFontSize);
    await _prefs.setDouble(_subBorderSizeKey, clampedBorderSize);
    await _prefs.setInt(_subVerticalPosKey, clampedVerticalPos);
    await _prefs.setInt(_subColorArgbKey, normalizedColorArgb);
    await _prefs.setDouble(_subBgOpacityKey, clampedBgOpacity);
    await _prefs.setBool(_subOverrideAssKey, style.overrideAss);
  }
}

@riverpod
Future<PlaybackPreferencesStorage> playbackPreferencesStorage(Ref ref) async {
  final prefs = await SharedPreferences.getInstance();
  return PlaybackPreferencesStorage(prefs);
}
