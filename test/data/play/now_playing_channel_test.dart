import 'dart:async';

import 'package:animeko_flutter/data/play/now_playing_channel.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NowPlayingRemoteEvent', () {
    test('parses all supported remote command event maps', () {
      expect(
        NowPlayingRemoteEvent.fromMap(const {'type': 'play'}),
        const NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.play),
      );
      expect(
        NowPlayingRemoteEvent.fromMap(const {'type': 'pause'}),
        const NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.pause),
      );
      expect(
        NowPlayingRemoteEvent.fromMap(const {'type': 'togglePlayPause'}),
        const NowPlayingRemoteEvent(
          type: NowPlayingRemoteActionType.togglePlayPause,
        ),
      );
      expect(
        NowPlayingRemoteEvent.fromMap(const {'type': 'nextTrack'}),
        const NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.nextTrack),
      );
      expect(
        NowPlayingRemoteEvent.fromMap(const {'type': 'previousTrack'}),
        const NowPlayingRemoteEvent(
          type: NowPlayingRemoteActionType.previousTrack,
        ),
      );
      expect(
        NowPlayingRemoteEvent.fromMap(const {
          'type': 'seek',
          'positionMs': 42500,
        }),
        const NowPlayingRemoteEvent(
          type: NowPlayingRemoteActionType.seek,
          positionMs: 42500,
        ),
      );
    });

    test('throws FormatException on missing or unknown event type', () {
      expect(
        () => NowPlayingRemoteEvent.fromMap(const {}),
        throwsFormatException,
      );
      expect(
        () => NowPlayingRemoteEvent.fromMap(const {'type': 'fastForward'}),
        throwsFormatException,
      );
    });
  });

  group('NowPlayingChannel', () {
    const methodChannel = MethodChannel('animeko/now_playing');
    const eventChannel = EventChannel('animeko/now_playing_events');
    late List<MethodCall> calls;

    setUp(() {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
            calls.add(call);
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(eventChannel, null);
    });

    test('updateMetadata sends full metadata map over MethodChannel', () async {
      final channel = NowPlayingChannel(isSupported: true);
      const metadata = NowPlayingMetadata(
        title: '第03话 新しい魔法',
        artist: '葬送的芙莉莲',
        durationMs: 1440000,
        positionMs: 360000,
        isPlaying: true,
        rate: 1.25,
        canNext: true,
        canPrevious: false,
      );

      await channel.updateMetadata(metadata);

      expect(calls, hasLength(1));
      expect(calls.single.method, 'updateMetadata');
      expect(calls.single.arguments, {
        'title': '第03话 新しい魔法',
        'artist': '葬送的芙莉莲',
        'durationMs': 1440000,
        'positionMs': 360000,
        'isPlaying': true,
        'rate': 1.25,
        'canNext': true,
        'canPrevious': false,
      });
    });

    test('clear invokes clear method on MethodChannel', () async {
      final channel = NowPlayingChannel(isSupported: true);
      await channel.clear();

      expect(calls, hasLength(1));
      expect(calls.single.method, 'clear');
      expect(calls.single.arguments, isNull);
    });

    test('events decodes remote actions emitted from EventChannel', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(
            eventChannel,
            MockStreamHandler.inline(
              onListen: (arguments, events) {
                events.success(const {'type': 'play'});
                events.success(const {'type': 'pause'});
                events.success(const {'type': 'togglePlayPause'});
                events.success(const {'type': 'nextTrack'});
                events.success(const {'type': 'previousTrack'});
                events.success(const {'type': 'seek', 'positionMs': 91000});
              },
            ),
          );

      final channel = NowPlayingChannel(isSupported: true);
      final received = await channel.events.take(6).toList();

      expect(received, const [
        NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.play),
        NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.pause),
        NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.togglePlayPause),
        NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.nextTrack),
        NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.previousTrack),
        NowPlayingRemoteEvent(
          type: NowPlayingRemoteActionType.seek,
          positionMs: 91000,
        ),
      ]);
    });

    test(
      'short-circuits calls and returns empty stream when isSupported is false',
      () async {
        final channel = NowPlayingChannel(isSupported: false);
        await channel.updateMetadata(
          const NowPlayingMetadata(
            title: 'Ep 1',
            durationMs: 1000,
            positionMs: 0,
            isPlaying: false,
          ),
        );
        await channel.clear();
        final events = await channel.events.toList();

        expect(calls, isEmpty);
        expect(events, isEmpty);
      },
    );

    test(
      'gracefully handles MissingPluginException when native plugin is unregistered',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(eventChannel, null);

        final channel = NowPlayingChannel(isSupported: true);
        await channel.updateMetadata(
          const NowPlayingMetadata(
            title: 'Ep 1',
            durationMs: 1000,
            positionMs: 500,
            isPlaying: true,
          ),
        );
        await channel.clear();
        final events = await channel.events.toList();

        expect(events, isEmpty);
      },
    );

    testWidgets(
      'widget lifecycle listening and clearing without mock handlers reports no FlutterError',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(eventChannel, null);

        final channel = NowPlayingChannel(isSupported: true);
        final received = <NowPlayingRemoteEvent>[];

        await tester.pumpWidget(
          _TestNowPlayingHost(channel: channel, onEvent: received.add),
        );
        await tester.pump();

        // Unmount widget (triggers subscription cancel + clear in dispose).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(received, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    test('nowPlayingChannelProvider stays alive across reads', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final first = container.read(nowPlayingChannelProvider);
      final second = container.read(nowPlayingChannelProvider);
      expect(identical(first, second), isTrue);
    });
  });
}

class _TestNowPlayingHost extends StatefulWidget {
  const _TestNowPlayingHost({required this.channel, required this.onEvent});

  final NowPlayingChannel channel;
  final void Function(NowPlayingRemoteEvent) onEvent;

  @override
  State<_TestNowPlayingHost> createState() => _TestNowPlayingHostState();
}

class _TestNowPlayingHostState extends State<_TestNowPlayingHost> {
  StreamSubscription<NowPlayingRemoteEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.channel.events.listen(widget.onEvent);
    unawaited(
      widget.channel.updateMetadata(
        const NowPlayingMetadata(
          title: 'Ep 1',
          durationMs: 1000,
          positionMs: 500,
          isPlaying: true,
        ),
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(widget.channel.clear());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
