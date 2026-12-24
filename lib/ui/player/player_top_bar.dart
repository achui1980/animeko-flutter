// lib/ui/player/player_top_bar.dart
import 'package:flutter/material.dart';

/// Top bar for [PlayerScreen], pairing navigation + episode/source context on
/// the left with a dedicated cross-platform cast capsule in the top-right
/// corner.
///
/// Low-frequency tools (such as screenshot) live in `PlayerBottomBar`'s
/// overflow menu so the top-right corner stays exclusively reserved for
/// casting status and device switching.
class PlayerTopBar extends StatelessWidget {
  const PlayerTopBar({
    super.key,
    required this.title,
    this.sourceBadge,
    required this.onBack,
    required this.castButtonVisible,
    this.isCasting = false,
    this.castingDeviceName,
    this.onOpenCastSheet,
    this.onUnsupportedCastTap,
  });

  final String title;
  final String? sourceBadge;
  final VoidCallback onBack;

  /// Whether a cast-eligible playback candidate is available and the cast
  /// capsule should be shown.
  final bool castButtonVisible;

  /// Whether AirPlay or DLNA external playback is currently active.
  final bool isCasting;

  /// Connected AirPlay or DLNA receiver name when [isCasting] is `true`.
  final String? castingDeviceName;

  /// Opens `CastDeviceSheet` when the user taps the cast capsule.
  final VoidCallback? onOpenCastSheet;

  /// Shown as a muted `不可投屏` capsule when [castButtonVisible] is `false`
  /// because the current source cannot be cast (e.g. LAN proxy unavailable),
  /// giving one-tap guidance to switch sources.
  final VoidCallback? onUnsupportedCastTap;

  @override
  Widget build(BuildContext context) {
    final trimmedBadge = sourceBadge?.trim();

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xCC000000), Color(0x66000000), Colors.transparent],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(6, 4, 12, 12),
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showBadge =
                trimmedBadge != null &&
                trimmedBadge.isNotEmpty &&
                constraints.maxWidth >= 360;

            return Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  tooltip: '返回',
                  onPressed: onBack,
                ),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (showBadge) ...[
                        const SizedBox(width: 8),
                        Container(
                          key: const Key('player-source-badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                            ),
                          ),
                          child: Text(
                            trimmedBadge,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (castButtonVisible)
                  Flexible(
                    flex: 0,
                    child: _CastTopBarCapsule(
                      key: const Key('cast-top-bar-button'),
                      isCasting: isCasting,
                      castingDeviceName: castingDeviceName,
                      onTap: onOpenCastSheet,
                    ),
                  ),
                if (!castButtonVisible && onUnsupportedCastTap != null)
                  Tooltip(
                    message: '当前片源不支持直接投屏，点击查看切换说明',
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(17),
                      child: InkWell(
                        key: const Key('unsupported-cast-button'),
                        borderRadius: BorderRadius.circular(17),
                        onTap: onUnsupportedCastTap,
                        child: Container(
                          height: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(17),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.cast_rounded,
                                size: 15,
                                color: Colors.white54,
                              ),
                              SizedBox(width: 5),
                              Text(
                                '不可投屏',
                                style: TextStyle(
                                  color: Colors.white60,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(width: 4),
                              Icon(
                                Icons.info_outline_rounded,
                                size: 14,
                                color: Colors.white38,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CastTopBarCapsule extends StatelessWidget {
  const _CastTopBarCapsule({
    super.key,
    required this.isCasting,
    this.castingDeviceName,
    this.onTap,
  });

  final bool isCasting;
  final String? castingDeviceName;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final trimmedDevice = castingDeviceName?.trim();
    final label = isCasting
        ? (trimmedDevice != null && trimmedDevice.isNotEmpty
              ? '投屏中 · $trimmedDevice'
              : '投屏中')
        : '投屏';

    final backgroundColor = isCasting
        ? const Color(0xFF0A84FF)
        : Colors.white.withValues(alpha: 0.14);
    final borderColor = isCasting
        ? const Color(0xFF64D2FF)
        : Colors.white.withValues(alpha: 0.28);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Material(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(17),
        child: InkWell(
          borderRadius: BorderRadius.circular(17),
          onTap: onTap,
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: borderColor, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isCasting ? Icons.cast_connected_rounded : Icons.cast_rounded,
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
        ),
      ),
    );
  }
}
