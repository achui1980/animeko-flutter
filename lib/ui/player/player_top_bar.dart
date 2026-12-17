// lib/ui/player/player_top_bar.dart
import 'package:flutter/material.dart';

import 'airplay_button.dart';

/// Custom top bar for [PlayerScreen], replacing the floating back button
/// that used to sit alone in the top-left corner.
///
/// The download button that used to live here has moved to
/// [PlayerBottomBar] (see the download UX overhaul design doc's decision
/// that neither the player's nor the subject page's download entry point
/// belongs in a top-right corner) -- [DownloadButtonState] now lives in
/// `download_badge_button.dart`, shared by the bottom bar, the subject
/// detail page, and the home screen.
///
/// Purely prop-driven so it is testable without a real [Player] --
/// except for [AirPlayButton], which is a `ConsumerStatefulWidget` (see
/// `airplay_button.dart`), so callers must still wrap this widget in a
/// Riverpod `ProviderScope` in tests.
class PlayerTopBar extends StatelessWidget {
  const PlayerTopBar({
    super.key,
    required this.title,
    required this.onBack,
    required this.onScreenshot,
    required this.castButtonVisible,
    this.onUnsupportedCastTap,
  });

  final String title;
  final VoidCallback onBack;
  final VoidCallback onScreenshot;

  /// Whether a cast-eligible playback candidate is available and the native
  /// `AVRoutePickerView` overlay should be shown (see `selectCastableSource`
  /// in `lib/domain/play/cast_eligibility.dart`).
  final bool castButtonVisible;

  /// Optional callback shown as a dimmed AirPlay button when
  /// [castButtonVisible] is `false` on macOS because the current source
  /// (e.g. Anime1 cookie stream or Mikan BT) does not support direct AirPlay
  /// URL casting, so tapping explains how to switch sources instead of
  /// making the cast entry disappear without explanation.
  final VoidCallback? onUnsupportedCastTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black45,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              tooltip: '返回',
              onPressed: onBack,
            ),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(color: Colors.white, fontSize: 16),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Stack(
              alignment: Alignment.center,
              children: [
                AirPlayButton(visible: castButtonVisible),
                if (!castButtonVisible && onUnsupportedCastTap != null)
                  IconButton(
                    key: const Key('unsupported-cast-button'),
                    icon: const Icon(Icons.airplay, color: Colors.white38),
                    tooltip: '当前片源不支持直接投屏',
                    onPressed: onUnsupportedCastTap,
                  ),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.camera_alt, color: Colors.white),
              tooltip: '截图',
              onPressed: onScreenshot,
            ),
          ],
        ),
      ),
    );
  }
}
