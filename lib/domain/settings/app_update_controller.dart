// lib/domain/settings/app_update_controller.dart
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_update_controller.g.dart';

/// Current semantic version of this build (mirrors `pubspec.yaml` `1.2.1+1`).
const String kCurrentAppVersion = '1.2.1';

/// GitHub REST API endpoint for the latest published release.
const String kGitHubLatestReleaseUrl =
    'https://api.github.com/repos/achui1980/animeko-flutter/releases/latest';

/// Fallback human-readable GitHub Releases page URL.
const String kGitHubReleasesPageUrl =
    'https://github.com/achui1980/animeko-flutter/releases';

/// Strips leading `v`/`V` and surrounding whitespace from a version tag.
String normalizeVersionTag(String raw) {
  final trimmed = raw.trim();
  if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
    return trimmed.substring(1).trim();
  }
  return trimmed;
}

/// Compares two semantic version strings (`a` vs `b`).
///
/// Returns a positive integer if `a > b`, `0` if `a == b`, or a negative
/// integer if `a < b`.
///
/// Supports optional `v` prefixes, `+` build metadata, standard pre-release
/// tags (`-alpha.1`, `-beta.2`, `-rc.1`), and this repository's CI release
/// suffixes (`-build.N`, which share the same semantic release level as the
/// unsuffixed `X.Y.Z` binary version unless both sides carry `-build.N`).
///
/// Throws [FormatException] if either string has an invalid numeric core.
int compareSemanticVersions(String a, String b) {
  final parsedA = _ParsedSemVer.parse(a);
  final parsedB = _ParsedSemVer.parse(b);

  if (parsedA.major != parsedB.major) {
    return parsedA.major.compareTo(parsedB.major);
  }
  if (parsedA.minor != parsedB.minor) {
    return parsedA.minor.compareTo(parsedB.minor);
  }
  if (parsedA.patch != parsedB.patch) {
    return parsedA.patch.compareTo(parsedB.patch);
  }

  // Handle `-build.N` suffixes produced by `.github/workflows/release.yml`.
  if (parsedA.ciBuildNumber != null || parsedB.ciBuildNumber != null) {
    if (parsedA.ciBuildNumber != null && parsedB.ciBuildNumber != null) {
      return parsedA.ciBuildNumber!.compareTo(parsedB.ciBuildNumber!);
    }
    if (parsedA.preRelease == null && parsedB.preRelease == null) {
      return 0;
    }
  }

  // Standard SemVer pre-release precedence: no pre-release > pre-release.
  final preA = parsedA.preRelease;
  final preB = parsedB.preRelease;
  if (preA == null && preB == null) return 0;
  if (preA == null) return 1;
  if (preB == null) return -1;

  final partsA = preA.split('.');
  final partsB = preB.split('.');
  final minLen = partsA.length < partsB.length ? partsA.length : partsB.length;
  for (var i = 0; i < minLen; i++) {
    final idA = partsA[i];
    final idB = partsB[i];
    if (idA == idB) continue;
    final numA = int.tryParse(idA);
    final numB = int.tryParse(idB);
    if (numA != null && numB != null) {
      return numA.compareTo(numB);
    }
    if (numA != null) return -1;
    if (numB != null) return 1;
    return idA.compareTo(idB);
  }
  return partsA.length.compareTo(partsB.length);
}

/// Returns `true` when [latestVersion] is strictly newer than [currentVersion].
bool isNewerSemanticVersion({
  required String latestVersion,
  required String currentVersion,
}) {
  return compareSemanticVersions(latestVersion, currentVersion) > 0;
}

class _ParsedSemVer {
  const _ParsedSemVer({
    required this.major,
    required this.minor,
    required this.patch,
    this.preRelease,
    this.ciBuildNumber,
  });

  final int major;
  final int minor;
  final int patch;
  final String? preRelease;
  final int? ciBuildNumber;

  static final RegExp _ciBuildPattern = RegExp(r'^build\.(\d+)$');

  static _ParsedSemVer parse(String input) {
    final normalized = normalizeVersionTag(input);
    if (normalized.isEmpty) {
      throw FormatException('Empty version string', input);
    }

    final withoutBuildMeta = normalized.split('+').first;
    final dashIndex = withoutBuildMeta.indexOf('-');
    final corePart = dashIndex == -1
        ? withoutBuildMeta
        : withoutBuildMeta.substring(0, dashIndex);
    final suffixPart = dashIndex == -1
        ? null
        : withoutBuildMeta.substring(dashIndex + 1);

    final segments = corePart.split('.');
    if (segments.isEmpty || segments.length > 3) {
      throw FormatException('Invalid semantic version core', input);
    }

    final major = int.tryParse(segments[0]);
    final minor = segments.length > 1 ? int.tryParse(segments[1]) : 0;
    final patch = segments.length > 2 ? int.tryParse(segments[2]) : 0;
    if (major == null ||
        minor == null ||
        patch == null ||
        major < 0 ||
        minor < 0 ||
        patch < 0) {
      throw FormatException('Non-numeric semantic version segment', input);
    }

    int? ciBuildNumber;
    String? preRelease;
    if (suffixPart != null && suffixPart.isNotEmpty) {
      final buildMatch = _ciBuildPattern.firstMatch(suffixPart);
      if (buildMatch != null) {
        ciBuildNumber = int.tryParse(buildMatch.group(1)!);
      } else {
        preRelease = suffixPart;
      }
    }

    return _ParsedSemVer(
      major: major,
      minor: minor,
      patch: patch,
      preRelease: preRelease,
      ciBuildNumber: ciBuildNumber,
    );
  }
}

sealed class AppUpdateState {
  const AppUpdateState({required this.currentVersion});

  final String currentVersion;
}

final class AppUpdateIdle extends AppUpdateState {
  const AppUpdateIdle({required super.currentVersion});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppUpdateIdle && other.currentVersion == currentVersion;

  @override
  int get hashCode => Object.hash(runtimeType, currentVersion);
}

final class AppUpdateChecking extends AppUpdateState {
  const AppUpdateChecking({required super.currentVersion});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppUpdateChecking && other.currentVersion == currentVersion;

  @override
  int get hashCode => Object.hash(runtimeType, currentVersion);
}

final class AppUpdateAvailable extends AppUpdateState {
  const AppUpdateAvailable({
    required super.currentVersion,
    required this.latestVersion,
    required this.releaseUrl,
    required this.releaseNotes,
    this.releaseName,
    this.publishedAt,
  });

  final String latestVersion;
  final String releaseUrl;
  final String releaseNotes;
  final String? releaseName;
  final String? publishedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppUpdateAvailable &&
          other.currentVersion == currentVersion &&
          other.latestVersion == latestVersion &&
          other.releaseUrl == releaseUrl &&
          other.releaseNotes == releaseNotes &&
          other.releaseName == releaseName &&
          other.publishedAt == publishedAt;

  @override
  int get hashCode => Object.hash(
    runtimeType,
    currentVersion,
    latestVersion,
    releaseUrl,
    releaseNotes,
    releaseName,
    publishedAt,
  );
}

final class AppUpdateUpToDate extends AppUpdateState {
  const AppUpdateUpToDate({
    required super.currentVersion,
    required this.latestVersion,
  });

  final String latestVersion;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppUpdateUpToDate &&
          other.currentVersion == currentVersion &&
          other.latestVersion == latestVersion;

  @override
  int get hashCode => Object.hash(runtimeType, currentVersion, latestVersion);
}

final class AppUpdateError extends AppUpdateState {
  const AppUpdateError({required super.currentVersion, required this.message});

  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppUpdateError &&
          other.currentVersion == currentVersion &&
          other.message == message;

  @override
  int get hashCode => Object.hash(runtimeType, currentVersion, message);
}

/// Unauthenticated Dio client dedicated to GitHub Release checks so Ani API
/// bearer tokens are never attached to third-party requests.
@riverpod
Dio githubReleaseDio(Ref ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: const {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'AniMeow/$kCurrentAppVersion',
      },
    ),
  );
  ref.onDispose(dio.close);
  return dio;
}

@riverpod
String currentAppVersion(Ref ref) => kCurrentAppVersion;

@Riverpod(keepAlive: true)
class AppUpdateController extends _$AppUpdateController {
  @override
  AppUpdateState build() {
    final version = ref.watch(currentAppVersionProvider);
    return AppUpdateIdle(currentVersion: version);
  }

  void _setStateIfMounted(AppUpdateState next) {
    if (ref.mounted) {
      state = next;
    }
  }

  Future<AppUpdateState> checkForUpdate() async {
    final current = ref.read(currentAppVersionProvider);
    _setStateIfMounted(AppUpdateChecking(currentVersion: current));

    try {
      final dio = ref.read(githubReleaseDioProvider);
      final response = await dio.get<Map<String, dynamic>>(
        kGitHubLatestReleaseUrl,
      );
      final data = response.data;
      final rawTag = data?['tag_name'] as String?;
      if (rawTag == null || rawTag.trim().isEmpty) {
        final err = AppUpdateError(
          currentVersion: current,
          message: '获取到的版本信息格式无效，请稍后重试',
        );
        _setStateIfMounted(err);
        return err;
      }

      final normalizedLatest = normalizeVersionTag(rawTag);
      final newer = isNewerSemanticVersion(
        latestVersion: normalizedLatest,
        currentVersion: current,
      );

      if (newer) {
        final rawUrl = (data?['html_url'] as String?)?.trim();
        final rawBody = (data?['body'] as String?)?.trim();
        final rawName = (data?['name'] as String?)?.trim();
        final publishedAt = (data?['published_at'] as String?)?.trim();
        final nextState = AppUpdateAvailable(
          currentVersion: current,
          latestVersion: normalizedLatest,
          releaseUrl: (rawUrl != null && rawUrl.isNotEmpty)
              ? rawUrl
              : kGitHubReleasesPageUrl,
          releaseNotes: (rawBody != null && rawBody.isNotEmpty)
              ? rawBody
              : '暂无更新日志说明。',
          releaseName: (rawName != null && rawName.isNotEmpty) ? rawName : null,
          publishedAt: (publishedAt != null && publishedAt.isNotEmpty)
              ? publishedAt
              : null,
        );
        _setStateIfMounted(nextState);
        return nextState;
      }

      final upToDate = AppUpdateUpToDate(
        currentVersion: current,
        latestVersion: normalizedLatest,
      );
      _setStateIfMounted(upToDate);
      return upToDate;
    } on DioException catch (e) {
      final err = AppUpdateError(
        currentVersion: current,
        message: _describeDioError(e),
      );
      _setStateIfMounted(err);
      return err;
    } on FormatException {
      final err = AppUpdateError(
        currentVersion: current,
        message: '解析远程版本号失败，请稍后重试',
      );
      _setStateIfMounted(err);
      return err;
    } catch (_) {
      final err = AppUpdateError(
        currentVersion: current,
        message: '检查更新失败，请检查网络连接后重试',
      );
      _setStateIfMounted(err);
      return err;
    }
  }

  String _describeDioError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return '连接 GitHub 超时，请检查网络或代理设置后重试';
      case DioExceptionType.badResponse:
        final statusCode = error.response?.statusCode;
        if (statusCode == 403 || statusCode == 429) {
          return 'GitHub API 请求过于频繁，请稍后再试';
        }
        if (statusCode == 404) {
          return '暂未找到已发布的版本信息';
        }
        return 'GitHub 服务响应异常（HTTP ${statusCode ?? '未知'}），请稍后重试';
      case DioExceptionType.cancel:
        return '检查更新已取消';
      case DioExceptionType.badCertificate:
        return '证书校验失败，请检查系统时间或网络代理设置';
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return '无法连接 GitHub，请检查网络或代理设置后重试';
    }
  }
}
