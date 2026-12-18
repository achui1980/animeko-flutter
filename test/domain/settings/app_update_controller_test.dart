// test/domain/settings/app_update_controller_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:animeko_flutter/domain/settings/app_update_controller.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubHttpClientAdapter implements HttpClientAdapter {
  _StubHttpClientAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dioReturningJson(
  Object body, {
  int statusCode = 200,
  void Function(RequestOptions options)? onRequest,
}) {
  final dio = Dio();
  dio.httpClientAdapter = _StubHttpClientAdapter((options) async {
    onRequest?.call(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  });
  return dio;
}

Dio _dioThrowing(DioException Function(RequestOptions options) errorBuilder) {
  final dio = Dio();
  dio.httpClientAdapter = _StubHttpClientAdapter((options) async {
    throw errorBuilder(options);
  });
  return dio;
}

void main() {
  test('current app version matches pubspec version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)(?:\+\d+)?\s*$',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(
      match,
      isNotNull,
      reason: 'pubspec.yaml must declare a semantic version',
    );
    expect(kCurrentAppVersion, match!.group(1));
  });

  test(
    'version sync gate accepts matching tags and rejects mismatches',
    () {
      for (final tag in [
        'v$kCurrentAppVersion',
        'v$kCurrentAppVersion-build.6',
      ]) {
        final result = Process.runSync('bash', [
          'scripts/check_version_sync.sh',
          tag,
        ]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
      }
      final mismatch = Process.runSync('bash', [
        'scripts/check_version_sync.sh',
        'v$kCurrentAppVersion.999',
      ]);
      expect(mismatch.exitCode, isNot(0));
      expect('${mismatch.stderr}', contains('$kCurrentAppVersion.999'));
    },
    skip: Platform.isWindows ? 'Shell gate is exercised by macOS CI' : false,
  );

  group('compareSemanticVersions', () {
    test('treats v-prefix and +build metadata as equal', () {
      expect(compareSemanticVersions('v1.2.1', '1.2.1'), 0);
      expect(compareSemanticVersions('1.2.1+1', '1.2.1'), 0);
      expect(compareSemanticVersions('v1.2.1+99', '1.2.1'), 0);
    });

    test('compares major, minor, and patch numbers', () {
      expect(compareSemanticVersions('2.0.0', '1.9.9'), greaterThan(0));
      expect(compareSemanticVersions('1.3.0', '1.2.9'), greaterThan(0));
      expect(compareSemanticVersions('1.2.2', '1.2.1'), greaterThan(0));
      expect(compareSemanticVersions('1.2.0', '1.2.1'), lessThan(0));
    });

    test('handles -build.N CI release tags cleanly', () {
      expect(compareSemanticVersions('v1.2.1-build.42', '1.2.1'), 0);
      expect(
        compareSemanticVersions('1.2.1-build.10', '1.2.1-build.9'),
        greaterThan(0),
      );
      expect(
        compareSemanticVersions('v1.3.0-build.5', '1.2.1'),
        greaterThan(0),
      );
    });

    test('treats pre-release tags as older than final release', () {
      expect(compareSemanticVersions('1.2.1-rc.1', '1.2.1'), lessThan(0));
      expect(compareSemanticVersions('1.2.1', '1.2.1-beta.2'), greaterThan(0));
    });
  });

  group('AppUpdateController', () {
    test('initial state is AppUpdateIdle with current version', () {
      final container = ProviderContainer(
        overrides: [currentAppVersionProvider.overrideWithValue('1.2.1')],
      );
      addTearDown(container.dispose);

      final state = container.read(appUpdateControllerProvider);
      expect(state, const AppUpdateIdle(currentVersion: '1.2.1'));
    });

    test('returns AppUpdateAvailable when GitHub has a newer release', () async {
      RequestOptions? captured;
      final dio = _dioReturningJson({
        'tag_name': 'v1.3.0',
        'html_url':
            'https://github.com/achui1980/animeko-flutter/releases/tag/v1.3.0',
        'body': '### 新增\n- 内置 rqbit 引擎',
      }, onRequest: (options) => captured = options);

      final container = ProviderContainer(
        overrides: [
          githubReleaseDioProvider.overrideWithValue(dio),
          currentAppVersionProvider.overrideWithValue('1.2.1'),
        ],
      );
      addTearDown(container.dispose);

      final result = await container
          .read(appUpdateControllerProvider.notifier)
          .checkForUpdate();

      expect(captured?.uri.toString(), kGitHubLatestReleaseUrl);
      expect(
        result,
        const AppUpdateAvailable(
          currentVersion: '1.2.1',
          latestVersion: '1.3.0',
          releaseNotes: '### 新增\n- 内置 rqbit 引擎',
          releaseUrl:
              'https://github.com/achui1980/animeko-flutter/releases/tag/v1.3.0',
        ),
      );
      expect(container.read(appUpdateControllerProvider), result);
    });

    test('falls back to default release notes when body is blank', () async {
      final dio = _dioReturningJson({
        'tag_name': 'v1.4.0',
        'html_url':
            'https://github.com/achui1980/animeko-flutter/releases/tag/v1.4.0',
        'body': '   ',
      });

      final container = ProviderContainer(
        overrides: [
          githubReleaseDioProvider.overrideWithValue(dio),
          currentAppVersionProvider.overrideWithValue('1.2.1'),
        ],
      );
      addTearDown(container.dispose);

      final result = await container
          .read(appUpdateControllerProvider.notifier)
          .checkForUpdate();

      expect(result, isA<AppUpdateAvailable>());
      expect((result as AppUpdateAvailable).releaseNotes, '暂无更新日志说明。');
    });

    test(
      'returns AppUpdateUpToDate when latest tag equals or is older than current',
      () async {
        final dio = _dioReturningJson({
          'tag_name': 'v1.2.1',
          'html_url':
              'https://github.com/achui1980/animeko-flutter/releases/tag/v1.2.1',
          'body': 'Same release',
        });

        final container = ProviderContainer(
          overrides: [
            githubReleaseDioProvider.overrideWithValue(dio),
            currentAppVersionProvider.overrideWithValue('1.2.1'),
          ],
        );
        addTearDown(container.dispose);

        final result = await container
            .read(appUpdateControllerProvider.notifier)
            .checkForUpdate();

        expect(
          result,
          const AppUpdateUpToDate(
            currentVersion: '1.2.1',
            latestVersion: '1.2.1',
          ),
        );
      },
    );

    test(
      'returns Chinese error message on timeout or network failure',
      () async {
        final dio = _dioThrowing(
          (options) => DioException.connectionTimeout(
            timeout: const Duration(seconds: 10),
            requestOptions: options,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            githubReleaseDioProvider.overrideWithValue(dio),
            currentAppVersionProvider.overrideWithValue('1.2.1'),
          ],
        );
        addTearDown(container.dispose);

        final result = await container
            .read(appUpdateControllerProvider.notifier)
            .checkForUpdate();

        expect(result, isA<AppUpdateError>());
        expect((result as AppUpdateError).message, contains('超时'));
      },
    );

    test('returns rate-limit Chinese error message on HTTP 403', () async {
      final dio = _dioReturningJson({
        'message': 'API rate limit',
      }, statusCode: 403);

      final container = ProviderContainer(
        overrides: [
          githubReleaseDioProvider.overrideWithValue(dio),
          currentAppVersionProvider.overrideWithValue('1.2.1'),
        ],
      );
      addTearDown(container.dispose);

      final result = await container
          .read(appUpdateControllerProvider.notifier)
          .checkForUpdate();

      expect(result, isA<AppUpdateError>());
      expect((result as AppUpdateError).message, contains('频繁'));
    });

    test('currentAppVersionProvider matches 1.4.0 release version', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(kCurrentAppVersion, '1.4.0');
      expect(container.read(currentAppVersionProvider), '1.4.0');
    });
  });
}
