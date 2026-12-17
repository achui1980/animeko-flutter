import 'package:animeko_flutter/data/play/cast_event.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CastEvent.fromMap', () {
    test('parses an activated event with deviceName', () {
      final event = CastEvent.fromMap({
        'type': 'activated',
        'deviceName': '客厅电视',
      });
      expect(event.type, CastEventType.activated);
      expect(event.deviceName, '客厅电视');
    });

    test('parses a deactivated event with lastPositionMs', () {
      final event = CastEvent.fromMap({
        'type': 'deactivated',
        'lastPositionMs': 123456,
      });
      expect(event.type, CastEventType.deactivated);
      expect(event.lastPositionMs, 123456);
    });

    test('parses a failed event with reason', () {
      final event = CastEvent.fromMap({
        'type': 'failed',
        'reason': 'The requested URL was not found',
      });
      expect(event.type, CastEventType.failed);
      expect(event.reason, 'The requested URL was not found');
    });

    test(
      'parses a progress event with positionMs, durationMs, and isPlaying',
      () {
        final event = CastEvent.fromMap({
          'type': 'progress',
          'positionMs': 65000,
          'durationMs': 1440000,
          'isPlaying': true,
        });
        expect(event.type, CastEventType.progress);
        expect(event.positionMs, 65000);
        expect(event.durationMs, 1440000);
        expect(event.isPlaying, isTrue);
      },
    );

    test('parses pickerOpened and pickerClosed events', () {
      expect(
        CastEvent.fromMap({'type': 'pickerOpened'}).type,
        CastEventType.pickerOpened,
      );
      expect(
        CastEvent.fromMap({'type': 'pickerClosed'}).type,
        CastEventType.pickerClosed,
      );
    });

    test('throws a FormatException when "type" is missing', () {
      expect(
        () => CastEvent.fromMap({'reason': 'oops'}),
        throwsFormatException,
      );
    });

    test('throws a FormatException when "type" is not a recognized value', () {
      expect(
        () => CastEvent.fromMap({'type': 'something_new'}),
        throwsFormatException,
      );
    });
  });
}
