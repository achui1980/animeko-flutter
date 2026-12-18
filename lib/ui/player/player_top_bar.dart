// lib/ui/player/player_top_bar.dart
import 'package:flutter/material.dart';

import 'airplay_button.dart';

/// Top bar for [PlayerScreen], pairing navigation + episode/source context on
/// the left with a dedicated AirPlay cast capsule in the top-right corner.
///
/// Low-frequency tools (such as screenshot) live in [PlayerBottomBar]'s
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
    this.onUnsupportedCastTap,
  });

  final String title;
  final String? sourceBadge;
  final VoidCallback onBack;

  /// Whether a cast-eligible playback candidate is available and the native
  /// `AVRoutePickerView` overlay should be active.
  final bool castButtonVisible;

  /// Whether AirPlay external playback is currently active.
  final bool isCasting;

  /// Connected AirPlay receiver name when [isCasting] is `true`.
  final String? castingDeviceName;

  /// Shown as a muted `不可投屏` capsule on macOS when [castButtonVisible] is
  /// `false` because the current source (e.g. Anime1 cookie stream or Mikan BT)
  /// cannot be directly cast via URL, giving one-tap guidance to switch sources.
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
                Flexible(
                  flex: 0,
                  child: AirPlayButton(
                    visible: castButtonVisible,
                    isCasting: isCasting,
                    deviceName: castingDeviceName,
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
                                Icons.airplay_rounded,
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
