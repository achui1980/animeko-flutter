// lib/ui/player/skip_segment_slider_track.dart
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:flutter/material.dart';

class SkipSegmentSliderTrackShape extends RoundedRectSliderTrackShape {
  const SkipSegmentSliderTrackShape({
    required this.segments,
    required this.duration,
  });

  static const Color openingColor = Color(0xBFFFb300); // 0xFFFFB300 @ 75% alpha
  static const Color endingColor = Color(0xBF26C6DA); // 0xFF26C6DA @ 75% alpha

  final List<SkipSegment> segments;
  final Duration duration;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );

    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0 || segments.isEmpty) return;

    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    if (trackRect.width <= 0 || trackRect.height <= 0) return;

    final canvas = context.canvas;
    for (final segment in segments) {
      final color = switch (segment.kind) {
        SkipSegmentKind.opening => openingColor,
        SkipSegmentKind.ending => endingColor,
        SkipSegmentKind.recap => null,
      };
      if (color == null) continue;

      final startFrac = (segment.start.inMilliseconds / totalMs).clamp(
        0.0,
        1.0,
      );
      final endFrac = (segment.end.inMilliseconds / totalMs).clamp(0.0, 1.0);
      if (endFrac <= startFrac) continue;

      final left = trackRect.left + trackRect.width * startFrac;
      final right = trackRect.left + trackRect.width * endFrac;
      final rect = Rect.fromLTRB(left, trackRect.top, right, trackRect.bottom);
      final radius = Radius.circular(trackRect.height / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, radius),
        Paint()..color = color,
      );
    }
  }
}
