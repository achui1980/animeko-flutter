import 'package:flutter/material.dart';

/// Shown in place of the local `media_kit` video while `CastController` has an
/// active casting session. Play/pause/seek, episode switches, and disconnect
/// actions here are forwarded to the remote cast session by `PlayerScreen`.
class CastPlaceholder extends StatelessWidget {
  const CastPlaceholder({
    super.key,
    required this.deviceName,
    required this.isPlaying,
    required this.position,
    required this.duration,
    required this.onPlayPause,
    required this.onSeek,
    this.onPreviousEpisode,
    this.onNextEpisode,
    this.onOpenEpisodes,
    this.onDisconnect,
  });

  final String deviceName;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final VoidCallback onPlayPause;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onPreviousEpisode;
  final VoidCallback? onNextEpisode;
  final VoidCallback? onOpenEpisodes;
  final VoidCallback? onDisconnect;

  @override
  Widget build(BuildContext context) {
    final durationMs = duration.inMilliseconds;
    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: const Color(0xFF0A84FF).withValues(alpha: 0.16),
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFF0A84FF).withValues(alpha: 0.45),
                ),
              ),
              child: const Icon(
                Icons.cast_connected_rounded,
                color: Color(0xFF64D2FF),
                size: 36,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '正在投屏到 $deviceName',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            const Text(
              '点击下方“结束投屏”或右上角投屏按钮可切回本机播放',
              style: TextStyle(color: Colors.white54, fontSize: 12.5),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.skip_previous_rounded, size: 28),
                  color: Colors.white,
                  disabledColor: Colors.white30,
                  tooltip: '上一集 ([)',
                  onPressed: onPreviousEpisode,
                ),
                const SizedBox(width: 12),
                Material(
                  color: Colors.white.withValues(alpha: 0.14),
                  shape: const CircleBorder(),
                  child: IconButton(
                    iconSize: 34,
                    padding: const EdgeInsets.all(12),
                    icon: Icon(
                      isPlaying ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                    ),
                    tooltip: isPlaying ? '暂停' : '播放',
                    onPressed: onPlayPause,
                  ),
                ),
                const SizedBox(width: 12),
                IconButton(
                  icon: const Icon(Icons.skip_next_rounded, size: 28),
                  color: Colors.white,
                  disabledColor: Colors.white30,
                  tooltip: '下一集 (])',
                  onPressed: onNextEpisode,
                ),
              ],
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Slider(
                value: durationMs > 0
                    ? position.inMilliseconds.clamp(0, durationMs).toDouble()
                    : 0,
                max: durationMs > 0 ? durationMs.toDouble() : 1,
                onChanged: durationMs > 0
                    ? (value) => onSeek(Duration(milliseconds: value.round()))
                    : null,
              ),
            ),
            Text(
              '${_formatDuration(position)} / ${_formatDuration(duration)}',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            if (onOpenEpisodes != null || onDisconnect != null) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (onOpenEpisodes != null)
                    OutlinedButton.icon(
                      onPressed: onOpenEpisodes,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.28),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.playlist_play_rounded, size: 18),
                      label: const Text('选集 / 换源'),
                    ),
                  if (onDisconnect != null)
                    OutlinedButton.icon(
                      key: const Key('cast-disconnect-button'),
                      onPressed: onDisconnect,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFF8A80),
                        side: BorderSide(
                          color: const Color(
                            0xFFFF8A80,
                          ).withValues(alpha: 0.45),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.cast_connected_rounded, size: 18),
                      label: const Text('结束投屏'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatDuration(Duration value) {
    final safe = value.isNegative ? Duration.zero : value;
    final hours = safe.inHours;
    final minutes = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }
}
