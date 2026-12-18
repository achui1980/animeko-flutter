import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:animeko_flutter/data/torrent/rqbit_engine.dart';

class MockDio extends Mock implements Dio {}

Response<Map<String, dynamic>> _jsonResponse(Map<String, dynamic> body) =>
    Response(
      data: body,
      requestOptions: RequestOptions(path: '/'),
      statusCode: 200,
    );

void main() {
  group('AddTorrentResult.pickVideoFile', () {
    test('picks the single file when there is only one', () {
      const result = AddTorrentResult(
        id: 0,
        files: [TorrentFileInfo(index: 0, name: 'movie.mp4', length: 1000)],
      );
      expect(result.pickVideoFile(), 0);
    });

    test(
      'picks the largest file when there are multiple and no episodeInSet given',
      () {
        const result = AddTorrentResult(
          id: 0,
          files: [
            TorrentFileInfo(index: 0, name: 'sample.mp4', length: 10),
            TorrentFileInfo(index: 1, name: 'episode.mp4', length: 1000),
          ],
        );
        expect(result.pickVideoFile(), 1);
      },
    );

    test('matches episodeInSet across common fansub naming conventions and '
        'ignores resolution/codec numbers and subtitle sidecars', () {
      const bracketPack = AddTorrentResult(
        id: 1,
        files: [
          TorrentFileInfo(
            index: 0,
            name: 'Season 01/[Sakurato] Frieren [01][HEVC-10bit 1080p AAC].mkv',
            length: 900,
          ),
          TorrentFileInfo(
            index: 1,
            name:
                'Season 01/[Sakurato] Frieren [02v2][HEVC-10bit 1080p AAC].mkv',
            length: 850,
          ),
          TorrentFileInfo(
            index: 2,
            name:
                'Season 01/[Sakurato] Frieren [02v2][HEVC-10bit 1080p AAC].ass',
            length: 9999,
          ),
          TorrentFileInfo(
            index: 3,
            name:
                'Season 01/[Sakurato] Frieren [03][HEVC-10bit 2160p x265].mp4',
            length: 2000,
          ),
        ],
      );
      expect(bracketPack.pickVideoFile(episodeInSet: 1), 0);
      expect(bracketPack.pickVideoFile(episodeInSet: 2), 1);
      expect(bracketPack.pickVideoFile(episodeInSet: 3), 3);

      const dashAndEpPack = AddTorrentResult(
        id: 2,
        files: [
          TorrentFileInfo(
            index: 0,
            name: '[SubsPlease] Show - 05 (1080p) [1080264A].mkv',
            length: 700,
          ),
          TorrentFileInfo(
            index: 1,
            name: 'Show.S01E06.720p.x264.mp4',
            length: 500,
          ),
          TorrentFileInfo(
            index: 2,
            name: '[LoliHouse] Show - EP07 [WebRip 1080p HEVC-10bit].mkv',
            length: 650,
          ),
          TorrentFileInfo(
            index: 3,
            name: '[某字幕组] 孤独摇滚 第08话 [1080P][x264].mp4',
            length: 600,
          ),
          TorrentFileInfo(
            index: 4,
            name: '[某字幕组] 孤独摇滚 第09集 [720p].mp4',
            length: 450,
          ),
        ],
      );
      expect(dashAndEpPack.pickVideoFile(episodeInSet: 5), 0);
      expect(dashAndEpPack.pickVideoFile(episodeInSet: 6), 1);
      expect(dashAndEpPack.pickVideoFile(episodeInSet: 7), 2);
      expect(dashAndEpPack.pickVideoFile(episodeInSet: 8), 3);
      expect(dashAndEpPack.pickVideoFile(episodeInSet: 9), 4);
    });

    test(
      'picks largest matching video when multiple qualities exist for same episode, '
      'and falls back to largest video when episodeInSet has no match',
      () {
        const multiQuality = AddTorrentResult(
          id: 3,
          files: [
            TorrentFileInfo(
              index: 0,
              name: '[Group] Show [01][720p][x264].mp4',
              length: 300,
            ),
            TorrentFileInfo(
              index: 1,
              name: '[Group] Show [01][1080p][x265].mkv',
              length: 800,
            ),
            TorrentFileInfo(
              index: 2,
              name: '[Group] Show [02][2160p][x265].mkv',
              length: 2500,
            ),
          ],
        );
        expect(multiQuality.pickVideoFile(episodeInSet: 1), 1);
        // Episode 99 does not exist -> falls back to largest video (index 2).
        expect(multiQuality.pickVideoFile(episodeInSet: 99), 2);
        // Resolution/codec numbers like 1080 or 264 must NOT match as episode numbers.
        expect(multiQuality.pickVideoFile(episodeInSet: 720), 2);
        expect(multiQuality.pickVideoFile(episodeInSet: 264), 2);
      },
    );
  });

  group('RqbitEngine (Dio request construction)', () {
    late MockDio dio;
    late RqbitEngine engine;

    setUp(() {
      dio = MockDio();
      engine = RqbitEngine.forTesting(dio, port: 3030);
    });

    test(
      'selectOnlyFiles sends selected indices and tolerates failure',
      () async {
        when(
          () => dio.post<dynamic>(any(), data: any(named: 'data')),
        ).thenAnswer((_) async => _jsonResponse({}));
        await engine.selectOnlyFiles(7, [2]);
        verify(
          () => dio.post<dynamic>(
            'http://127.0.0.1:3030/torrents/7/update_only_files',
            data: {
              'only_files': [2],
            },
          ),
        ).called(1);
        when(
          () => dio.post<dynamic>(any(), data: any(named: 'data')),
        ).thenThrow(StateError('unsupported'));
        await expectLater(engine.selectOnlyFiles(7, [2]), completes);
      },
    );

    test('parses v9 live torrent stats and tolerates missing engine', () async {
      when(() => dio.get<Map<String, dynamic>>(any())).thenAnswer(
        (_) async => _jsonResponse({
          'state': 'live',
          'progress_bytes': 25,
          'total_bytes': 100,
          'finished': false,
          'live': {
            'download_speed': {'mbps': 1.5, 'human_readable': '1.50 MiB/s'},
            'snapshot': {
              'peer_stats': {'live': 5, 'connecting': 3},
            },
          },
        }),
      );
      final stats = (await engine.getTorrentStats(7))!;
      expect(stats.state, 'live');
      expect(stats.progressFraction, .25);
      expect(stats.downloadSpeedBytesPerSec, 1572864);
      expect(stats.speedHumanReadable, '1.50 MiB/s');
      expect(stats.livePeers, 5);
      expect(stats.connectingPeers, 3);
      expect(stats.finished, isFalse);
      expect(await RqbitEngine().getTorrentStats(7), isNull);
    });

    test('parses top-level byte speeds and peers', () async {
      when(() => dio.get<Map<String, dynamic>>(any())).thenAnswer(
        (_) async => _jsonResponse({
          'state': 'paused',
          'total_bytes': 0,
          'download_speed': {'bytes_per_sec': 1024},
          'peers': {'live': 2, 'connecting': 1},
          'finished': true,
        }),
      );
      final stats = (await engine.getTorrentStats(7))!;
      expect(stats.downloadSpeedBytesPerSec, 1024);
      expect(stats.progressFraction, 0);
      expect(stats.livePeers, 2);
      expect(stats.connectingPeers, 1);
      expect(stats.finished, isTrue);
    });

    test('addTorrent POSTs raw bytes to /torrents', () async {
      when(
        () => dio.post<Map<String, dynamic>>(any(), data: any(named: 'data')),
      ).thenAnswer(
        (_) async => _jsonResponse({
          'id': 0,
          'details': {
            'files': [
              {'name': 'a.mp4', 'length': 100},
            ],
          },
        }),
      );

      final bytes = [1, 2, 3];
      final result = await engine.addTorrent(bytes);

      expect(result.id, 0);
      expect(result.files.single.name, 'a.mp4');
      expect(result.files.single.length, 100);

      final captured = verify(
        () => dio.post<Map<String, dynamic>>(
          captureAny(),
          data: captureAny(named: 'data'),
        ),
      ).captured;
      expect(captured[0], 'http://127.0.0.1:3030/torrents');
      expect(captured[1], bytes);
    });

    test('streamUrl builds the correct loopback URL', () {
      final url = engine.streamUrl(5, fileIndex: 2);
      expect(url, 'http://127.0.0.1:3030/torrents/5/stream/2');
    });

    test('deleteTorrent POSTs to /torrents/{id}/delete', () async {
      when(
        () => dio.post<dynamic>(any()),
      ).thenAnswer((_) async => _jsonResponse({}));

      await engine.deleteTorrent(7);

      verify(
        () => dio.post<dynamic>('http://127.0.0.1:3030/torrents/7/delete'),
      ).called(1);
    });

    test(
      'deleteTorrent swallows DioException (cleanup failures are non-fatal)',
      () async {
        when(
          () => dio.post<dynamic>(any()),
        ).thenThrow(DioException(requestOptions: RequestOptions(path: '/')));

        // Should not throw.
        await engine.deleteTorrent(7);
      },
    );

    test(
      'deleteTorrent rethrows non-Dio exceptions instead of swallowing them',
      () async {
        when(() => dio.post<dynamic>(any())).thenThrow(StateError('boom'));

        await expectLater(engine.deleteTorrent(7), throwsA(isA<StateError>()));
      },
    );
  });

  group('RqbitEngine.resolveBinaryPath', () {
    // A GUI-launched macOS .app inherits a minimal PATH that does NOT
    // include /opt/homebrew/bin, so a bare 'rqbit' lookup fails with
    // "ProcessException: No such file or directory".
    const guiPath = '/usr/bin:/bin:/usr/sbin:/sbin';
    const appExecutable = '/Applications/AniMeow.app/Contents/MacOS/AniMeow';
    const bundled = '/Applications/AniMeow.app/Contents/Resources/rqbit';

    String resolve({
      Map<String, String> environment = const {'PATH': guiPath},
      String resolvedExecutable = appExecutable,
      required Set<String> existing,
    }) => RqbitEngine.resolveBinaryPath(
      environment: environment,
      resolvedExecutable: resolvedExecutable,
      isExecutable: existing.contains,
    );

    test('prefers the binary bundled inside the .app Resources dir', () {
      expect(resolve(existing: {bundled, '/opt/homebrew/bin/rqbit'}), bundled);
    });

    test('honours the ANIMEKO_RQBIT_PATH override above everything else', () {
      expect(
        resolve(
          environment: const {'PATH': guiPath, 'ANIMEKO_RQBIT_PATH': '/tmp/rq'},
          existing: {'/tmp/rq', bundled, '/opt/homebrew/bin/rqbit'},
        ),
        '/tmp/rq',
      );
    });

    test('falls back to entries of PATH when nothing is bundled', () {
      expect(
        resolve(
          environment: const {'PATH': '/usr/bin:/my/tools'},
          existing: {'/my/tools/rqbit'},
        ),
        '/my/tools/rqbit',
      );
    });

    test('finds a Homebrew install even when it is absent from PATH', () {
      expect(
        resolve(existing: {'/opt/homebrew/bin/rqbit'}),
        '/opt/homebrew/bin/rqbit',
      );
    });

    test('finds an Intel-Homebrew / MacPorts install', () {
      expect(
        resolve(existing: {'/usr/local/bin/rqbit'}),
        '/usr/local/bin/rqbit',
      );
      expect(
        resolve(existing: {'/opt/local/bin/rqbit'}),
        '/opt/local/bin/rqbit',
      );
    });

    test('finds a Cargo install under HOME/.cargo/bin/rqbit', () {
      expect(
        resolve(
          environment: const {'PATH': guiPath, 'HOME': '/Users/alice'},
          existing: {'/Users/alice/.cargo/bin/rqbit'},
        ),
        '/Users/alice/.cargo/bin/rqbit',
      );
    });

    test('throws an actionable error listing where it looked', () {
      Object? error;
      try {
        resolve(existing: const {});
      } catch (e) {
        error = e;
      }
      expect(error, isA<RqbitBinaryNotFoundException>());
      final message = error.toString();
      // Must tell the user how to fix it, not just "No such file or directory".
      expect(message, contains('brew install rqbit'));
      expect(message, contains('ANIMEKO_RQBIT_PATH'));
      expect(message, contains('/opt/homebrew/bin/rqbit'));
      expect(
        (error as RqbitBinaryNotFoundException).searchedPaths,
        contains(bundled),
      );
    });
  });

  group('RqbitEngine lifecycle & temp directory management', () {
    late Directory sandboxTempRoot;

    setUp(() async {
      sandboxTempRoot = await Directory.systemTemp.createTemp(
        'rqbit_engine_test_root_',
      );
    });

    tearDown(() async {
      if (await sandboxTempRoot.exists()) {
        await sandboxTempRoot.delete(recursive: true);
      }
    });

    test(
      'shutdown closes Dio and deletes the tracked output directory',
      () async {
        final activeDir = await sandboxTempRoot.createTemp('animeko_bt_');
        await File('${activeDir.path}/piece.bin').writeAsBytes([1, 2, 3, 4]);

        final dio = MockDio();
        final engine = RqbitEngine.forTesting(
          dio,
          port: 3030,
          outputDir: activeDir.path,
        );

        await engine.shutdown();

        verify(() => dio.close(force: true)).called(1);
        expect(await activeDir.exists(), isFalse);
      },
    );

    test(
      'getTempCacheSizeBytes and cleanupStaleTempDirs count and remove stale '
      'animeko_bt_ dirs while skipping active running engine dirs',
      () async {
        final activeDir = await sandboxTempRoot.createTemp(
          'animeko_bt_active_',
        );
        await File(
          '${activeDir.path}/live.bin',
        ).writeAsBytes(List<int>.filled(100, 1));

        final staleDir1 = await sandboxTempRoot.createTemp(
          'animeko_bt_stale1_',
        );
        await File(
          '${staleDir1.path}/old1.bin',
        ).writeAsBytes(List<int>.filled(40, 2));

        final staleDir2 = await sandboxTempRoot.createTemp(
          'animeko_bt_stale2_',
        );
        final nested = await Directory('${staleDir2.path}/sub').create();
        await File(
          '${nested.path}/old2.bin',
        ).writeAsBytes(List<int>.filled(60, 3));

        final unrelatedDir = await sandboxTempRoot.createTemp('other_app_');
        await File(
          '${unrelatedDir.path}/keep.bin',
        ).writeAsBytes(List<int>.filled(500, 4));

        final dio = MockDio();
        final engine = RqbitEngine.forTesting(
          dio,
          port: 3030,
          outputDir: activeDir.path,
        );
        addTearDown(engine.shutdown);

        final staleBytes = await RqbitEngine.getTempCacheSizeBytes(
          tempRoot: sandboxTempRoot,
        );
        expect(
          staleBytes,
          100,
        ); // 40 + 60, excluding active (100) & unrelated (500)

        await RqbitEngine.cleanupStaleTempDirs(tempRoot: sandboxTempRoot);

        expect(await staleDir1.exists(), isFalse);
        expect(await staleDir2.exists(), isFalse);
        expect(await activeDir.exists(), isTrue);
        expect(await unrelatedDir.exists(), isTrue);
        expect(
          await RqbitEngine.getTempCacheSizeBytes(tempRoot: sandboxTempRoot),
          0,
        );
      },
    );

    test(
      'rqbitEngineProvider shuts down engine when container disposes',
      () async {
        final activeDir = await sandboxTempRoot.createTemp('animeko_bt_prov_');
        await File('${activeDir.path}/chunk.bin').writeAsBytes([1, 2, 3]);

        final container = ProviderContainer();
        final engine = container.read(rqbitEngineProvider);
        engine.debugSetOutputDir(activeDir.path);

        container.dispose();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(await activeDir.exists(), isFalse);
      },
    );
  });
}
