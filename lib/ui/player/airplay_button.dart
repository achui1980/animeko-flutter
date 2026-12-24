// lib/ui/player/airplay_button.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/play/airplay_cast_channel.dart';

/// Renders the visual AirPlay capsule and synchronizes its exact global
/// bounding box and visibility with the native macOS `AVRoutePickerView`
/// overlay (`macos/Runner/AirPlayButtonOverlay.swift`).
///
/// On macOS, the native `AVRoutePickerView` spans the full capsule rectangle at
/// near-zero opacity so clicking anywhere on the icon or label opens the
/// native AirPlay route-picking popover while Flutter renders a crisp,
/// high-contrast capsule in both idle and active-casting states.
class AirPlayButton extends ConsumerStatefulWidget {
  const AirPlayButton({
    super.key,
    required this.visible,
    this.isCasting = false,
    this.deviceName,
    this.deferUntilRouteSettled = false,
  });

  final bool visible;
  final bool isCasting;
  final String? deviceName;

  /// When `true` (e.g. inside a modal bottom sheet), keeps the native macOS
  /// `AVRoutePickerView` hidden while the enclosing [ModalRoute] entrance/exit
  /// animation is in flight, only reporting `true` visibility and frame once
  /// the route animation reaches [AnimationStatus.completed].
  final bool deferUntilRouteSettled;

  @override
  ConsumerState<AirPlayButton> createState() => _AirPlayButtonState();
}

class _AirPlayButtonState extends ConsumerState<AirPlayButton> {
  final _key = GlobalKey();

  // Captured during lifecycle/build rather than read in dispose(): with
  // Riverpod 3.x, calling `ref.read`/`ref.watch` once a ConsumerStatefulElement
  // is unmounting throws a StateError.
  late AirPlayCastChannel _channel;
  Animation<double>? _routeAnimation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _channel = ref.read(airPlayCastChannelProvider);
    _updateRouteAnimationSubscription();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncNativeOverlay());
  }

  @override
  void didUpdateWidget(AirPlayButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateRouteAnimationSubscription();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncNativeOverlay());
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
    _routeAnimation = null;
    unawaited(_channel.setButtonVisible(false));
    super.dispose();
  }

  void _updateRouteAnimationSubscription() {
    final nextAnimation = widget.deferUntilRouteSettled
        ? ModalRoute.of(context)?.animation
        : null;
    if (identical(_routeAnimation, nextAnimation)) {
      return;
    }
    _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
    _routeAnimation = nextAnimation;
    _routeAnimation?.addStatusListener(_handleRouteAnimationStatus);
  }

  void _handleRouteAnimationStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncNativeOverlay());
      WidgetsBinding.instance.ensureVisualUpdate();
    } else {
      unawaited(_channel.setButtonVisible(false));
    }
  }

  void _syncNativeOverlay() {
    if (!mounted) return;
    final animation = _routeAnimation;
    final isRouteSettled =
        !widget.deferUntilRouteSettled ||
        animation == null ||
        animation.isCompleted;
    final effectiveVisible = widget.visible && isRouteSettled;
    if (!effectiveVisible) {
      unawaited(_channel.setButtonVisible(false));
      return;
    }
    final renderObject = _key.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      unawaited(_channel.setButtonVisible(false));
      return;
    }
    final offset = renderObject.localToGlobal(Offset.zero);
    unawaited(
      _channel.setButtonFrame(
        x: offset.dx,
        y: offset.dy,
        width: renderObject.size.width,
        height: renderObject.size.height,
      ),
    );
    unawaited(_channel.setButtonVisible(true));
  }

  @override
  Widget build(BuildContext context) {
    _channel = ref.watch(airPlayCastChannelProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncNativeOverlay());

    if (!widget.visible) {
      return SizedBox.shrink(key: _key);
    }

    final trimmedDevice = widget.deviceName?.trim();
    final label = widget.isCasting
        ? (trimmedDevice != null && trimmedDevice.isNotEmpty
              ? '投屏中 · $trimmedDevice'
              : '投屏中')
        : 'AirPlay 投屏';

    final backgroundColor = widget.isCasting
        ? const Color(0xFF0A84FF)
        : Colors.white.withValues(alpha: 0.14);
    final borderColor = widget.isCasting
        ? const Color(0xFF64D2FF)
        : Colors.white.withValues(alpha: 0.28);

    return ConstrainedBox(
      key: _key,
      constraints: const BoxConstraints(maxWidth: 220),
      child: Container(
        key: const Key('airplay-capsule'),
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              widget.isCasting
                  ? Icons.cast_connected_rounded
                  : Icons.airplay_rounded,
              size: 16,
              color: Colors.white,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
