// lib/ui/player/player_bottom_bar.dart
import 'dart:async';

import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/ui/player/skip_segment_slider_track.dart';
import 'package:flutter/material.dart';

import '../../data/settings/playback_preferences_storage.dart';
import '../download/download_badge_button.dart';

enum _MoreMenuAction { screenshot, videoFit, anime4k, download }

/// Custom bottom bar for [PlayerScreen], organized into clear visual zones:
/// - Left: core transport (`上一集`, prominent `播放/暂停`, `下一集`, `音量`, `+85s`)
/// - Right: labeled high-frequency pills (`倍速`, `字幕`, conditional `线路`, `选集`),
///   `•••` overflow menu (`截图保存`, `画面比例`, `离线缓存`), and far-right `全屏`.
///
/// Purely prop-driven so it is testable without a real `Player` or
/// Riverpod `ProviderScope`.
class PlayerBottomBar extends StatefulWidget {
  const PlayerBottomBar({
    super.key,
    required this.isPlaying,
    required this.position,
    required this.duration,
    required this.onPlayPause,
    this.onPreviousEpisode,
    this.onNextEpisode,
    this.onSkipIntro,
    required this.onSeek,
    required this.currentSpeed,
    required this.speedOptions,
    required this.onSpeedSelected,
    this.onTrackSwitch,
    this.showVolumeControl = true,
    this.volume = 100.0,
    this.isMuted = false,
    this.onToggleMute,
    this.onVolumeChanged,
    this.videoFit = BoxFit.contain,
    this.onVideoFitToggle,
    this.onScreenshot,
    required this.downloadState,
    required this.downloadActiveCount,
    required this.onDownloadTap,
    this.onLineSwitch,
    required this.onDrawerToggle,
    required this.onFullscreenToggle,
    required this.isFullscreen,
    this.onToggleMiniPlayer,
    this.isMiniPlayer = false,
    this.anime4kPreset = Anime4kPreset.off,
    this.onAnime4kTap,
    this.onMoreMenuVisibilityChanged,
    this.skipSegments = const [],
    this.skipIntroLabel,
  });

  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final VoidCallback onPlayPause;
  final VoidCallback? onPreviousEpisode;
  final VoidCallback? onNextEpisode;
  final VoidCallback? onSkipIntro;
  final ValueChanged<Duration> onSeek;
  final double currentSpeed;
  final List<double> speedOptions;
  final ValueChanged<double> onSpeedSelected;
  final VoidCallback? onTrackSwitch;
  final bool showVolumeControl;
  final double volume;
  final bool isMuted;
  final VoidCallback? onToggleMute;
  final ValueChanged<double>? onVolumeChanged;
  final BoxFit videoFit;
  final VoidCallback? onVideoFitToggle;
  final VoidCallback? onScreenshot;
  final DownloadButtonState downloadState;
  final int downloadActiveCount;
  final VoidCallback onDownloadTap;
  final VoidCallback? onLineSwitch;
  final VoidCallback onDrawerToggle;
  final VoidCallback onFullscreenToggle;
  final bool isFullscreen;
  final VoidCallback? onToggleMiniPlayer;
  final bool isMiniPlayer;
  final Anime4kPreset anime4kPreset;
  final VoidCallback? onAnime4kTap;
  final ValueChanged<bool>? onMoreMenuVisibilityChanged;
  final List<SkipSegment> skipSegments;
  final String? skipIntroLabel;

  static String fitLabel(BoxFit fit) => switch (fit) {
    BoxFit.cover => '铺满裁切',
    BoxFit.fill => '拉伸填充',
    _ => '默认适应',
  };

  @override
  State<PlayerBottomBar> createState() => _PlayerBottomBarState();
}

class _PlayerBottomBarState extends State<PlayerBottomBar> {
  final OverlayPortalController _volumeOverlayController =
      OverlayPortalController();
  final LayerLink _volumeLayerLink = LayerLink();
  bool _volumeVisible = false;
  Timer? _volumeCloseTimer;

  @override
  void dispose() {
    _volumeCloseTimer?.cancel();
    super.dispose();
  }

  void _setVolumeHover(bool hovered, {required bool useOverlay}) {
    _volumeCloseTimer?.cancel();
    if (hovered) {
      if (!_volumeVisible) {
        setState(() => _volumeVisible = true);
      }
      if (useOverlay && !_volumeOverlayController.isShowing) {
        _volumeOverlayController.show();
      }
    } else {
      _volumeCloseTimer = Timer(const Duration(milliseconds: 200), () {
        if (!mounted) return;
        setState(() => _volumeVisible = false);
        if (_volumeOverlayController.isShowing) {
          _volumeOverlayController.hide();
        }
      });
    }
  }

  String _formatDuration(Duration value) {
    final safe = value.isNegative ? Duration.zero : value;
    final hours = safe.inHours;
    final minutes = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  IconData _volumeIcon(double effectiveVolume) {
    if (widget.isMuted || effectiveVolume <= 0) {
      return Icons.volume_off_rounded;
    }
    if (effectiveVolume < 50) {
      return Icons.volume_down_rounded;
    }
    return Icons.volume_up_rounded;
  }

  IconData _fitIcon(BoxFit fit) => switch (fit) {
    BoxFit.cover => Icons.crop_free_rounded,
    BoxFit.fill => Icons.settings_overscan_rounded,
    _ => Icons.aspect_ratio_rounded,
  };

  String _downloadStatusLabel() => switch (widget.downloadState) {
    DownloadButtonState.downloading => '下载中 (${widget.downloadActiveCount})',
    DownloadButtonState.queued => '排队中 (${widget.downloadActiveCount})',
    DownloadButtonState.completed => '已缓存',
    DownloadButtonState.idle =>
      widget.downloadActiveCount > 0
          ? '下载中 (${widget.downloadActiveCount})'
          : '缓存本集',
  };

  IconData _downloadStatusIcon() => switch (widget.downloadState) {
    DownloadButtonState.downloading => Icons.downloading_rounded,
    DownloadButtonState.queued => Icons.schedule_rounded,
    DownloadButtonState.completed => Icons.download_done_rounded,
    DownloadButtonState.idle => Icons.download_outlined,
  };

  Color? _downloadBadgeDotColor() => switch (widget.downloadState) {
    DownloadButtonState.downloading ||
    DownloadButtonState.queued => const Color(0xFF0A84FF),
    DownloadButtonState.completed => const Color(0xFF30D158),
    DownloadButtonState.idle =>
      widget.downloadActiveCount > 0 ? const Color(0xFF0A84FF) : null,
  };

  Widget _buildVolumeSlider(double effectiveVolume) {
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      ),
      child: SizedBox(
        width: 84,
        child: Slider(
          key: const Key('volume-slider'),
          min: 0.0,
          max: 100.0,
          value: effectiveVolume,
          onChanged: widget.onVolumeChanged,
        ),
      ),
    );
  }

  Widget _buildVolumeControl({required bool isWide}) {
    final effectiveVolume = widget.isMuted
        ? 0.0
        : widget.volume.clamp(0.0, 100.0);
    final useOverlay = !isWide;

    if (!isWide && _volumeOverlayController.isShowing && !_volumeVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _volumeOverlayController.isShowing && !_volumeVisible) {
          _volumeOverlayController.hide();
        }
      });
    } else if (isWide && _volumeOverlayController.isShowing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _volumeOverlayController.isShowing) {
          _volumeOverlayController.hide();
        }
      });
    }

    return CompositedTransformTarget(
      link: _volumeLayerLink,
      child: OverlayPortal(
        controller: _volumeOverlayController,
        overlayChildBuilder: (context) {
          return CompositedTransformFollower(
            link: _volumeLayerLink,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topCenter,
            followerAnchor: Alignment.bottomCenter,
            offset: const Offset(0, -6),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: MouseRegion(
                onEnter: (_) => _setVolumeHover(true, useOverlay: true),
                onExit: (_) => _setVolumeHover(false, useOverlay: true),
                child: Material(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildVolumeSlider(effectiveVolume),
                        Text(
                          '${effectiveVolume.round()}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        child: MouseRegion(
          key: const Key('volume-hover-region'),
          onEnter: (_) => _setVolumeHover(true, useOverlay: useOverlay),
          onExit: (_) => _setVolumeHover(false, useOverlay: useOverlay),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onLongPress: useOverlay
                    ? () => _setVolumeHover(!_volumeVisible, useOverlay: true)
                    : null,
                child: IconButton(
                  key: const Key('volume-button'),
                  icon: Icon(_volumeIcon(effectiveVolume)),
                  tooltip: widget.isMuted ? '取消静音 (M)' : '静音 (M)',
                  onPressed: widget.onToggleMute,
                ),
              ),
              if (isWide && _volumeVisible) ...[
                _buildVolumeSlider(effectiveVolume),
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    '${effectiveVolume.round()}%',
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLabeledPill({
    required Key buttonKey,
    required IconData icon,
    required String label,
    required String tooltip,
    required bool showLabel,
    required VoidCallback? onPressed,
  }) {
    final enabled = onPressed != null;
    final fgColor = enabled ? Colors.white : Colors.white38;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: enabled ? 0.1 : 0.04),
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          key: buttonKey,
          borderRadius: BorderRadius.circular(15),
          onTap: onPressed,
          child: Container(
            height: 30,
            padding: EdgeInsets.symmetric(horizontal: showLabel ? 10 : 8),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: fgColor),
                if (showLabel) ...[
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      color: fgColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMoreMenuButton() {
    final badgeColor = _downloadBadgeDotColor();

    return PopupMenuButton<_MoreMenuAction>(
      key: const Key('player-more-menu-button'),
      tooltip: '更多操作',
      position: PopupMenuPosition.over,
      onOpened: () => widget.onMoreMenuVisibilityChanged?.call(true),
      onCanceled: () => widget.onMoreMenuVisibilityChanged?.call(false),
      onSelected: (action) {
        widget.onMoreMenuVisibilityChanged?.call(false);
        switch (action) {
          case _MoreMenuAction.screenshot:
            widget.onScreenshot?.call();
          case _MoreMenuAction.videoFit:
            widget.onVideoFitToggle?.call();
          case _MoreMenuAction.anime4k:
            widget.onAnime4kTap?.call();
          case _MoreMenuAction.download:
            widget.onDownloadTap();
        }
      },
      itemBuilder: (context) => [
        if (widget.onScreenshot != null)
          const PopupMenuItem<_MoreMenuAction>(
            key: Key('more-action-screenshot'),
            value: _MoreMenuAction.screenshot,
            child: Row(
              children: [
                Icon(Icons.camera_alt_outlined, size: 18),
                SizedBox(width: 10),
                Text('截图保存'),
              ],
            ),
          ),
        if (widget.onVideoFitToggle != null)
          PopupMenuItem<_MoreMenuAction>(
            key: const Key('more-action-video-fit'),
            value: _MoreMenuAction.videoFit,
            child: Row(
              children: [
                Icon(_fitIcon(widget.videoFit), size: 18),
                const SizedBox(width: 10),
                const Expanded(child: Text('画面比例')),
                const SizedBox(width: 12),
                Text(
                  PlayerBottomBar.fitLabel(widget.videoFit),
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ],
            ),
          ),
        if (widget.onAnime4kTap != null)
          PopupMenuItem<_MoreMenuAction>(
            key: const Key('more-action-anime4k'),
            value: _MoreMenuAction.anime4k,
            child: Builder(
              builder: (context) {
                final active = widget.anime4kPreset != Anime4kPreset.off;
                final colorScheme = Theme.of(context).colorScheme;
                return Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 18,
                      color: active ? colorScheme.primary : null,
                    ),
                    const SizedBox(width: 10),
                    const Text('Anime4K 超分'),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: active
                              ? BoxDecoration(
                                  color: colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                )
                              : null,
                          child: Text(
                            widget.anime4kPreset.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: active
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onSurfaceVariant,
                              fontSize: 12,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.normal,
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
        PopupMenuItem<_MoreMenuAction>(
          key: const Key('more-action-download'),
          value: _MoreMenuAction.download,
          child: Row(
            children: [
              Icon(_downloadStatusIcon(), size: 18),
              const SizedBox(width: 10),
              const Expanded(child: Text('离线缓存')),
              const SizedBox(width: 12),
              Text(
                _downloadStatusLabel(),
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
      child: Container(
        height: 30,
        width: 34,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(15),
        ),
        alignment: Alignment.center,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const Icon(Icons.more_horiz_rounded, size: 18, color: Colors.white),
            if (badgeColor != null)
              Positioned(
                right: -4,
                top: -4,
                child:
                    widget.downloadActiveCount > 0 &&
                        (widget.downloadState ==
                                DownloadButtonState.downloading ||
                            widget.downloadState == DownloadButtonState.queued)
                    ? Container(
                        key: const Key('more-menu-download-badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 0.5,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${widget.downloadActiveCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    : Container(
                        key: const Key('more-menu-download-badge'),
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: badgeColor,
                          shape: BoxShape.circle,
                        ),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;
    final sliderMax = durationMs > 0 ? durationMs.toDouble() : 1.0;
    final sliderValue = durationMs > 0
        ? widget.position.inMilliseconds.clamp(0, durationMs).toDouble()
        : 0.0;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Color(0x99000000), Color(0xDD000000)],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 720;
            final isCompactScroll = constraints.maxWidth < 560;
            final iconButtonStyle = IconButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white38,
              padding: EdgeInsets.all(isWide ? 6 : 5),
              minimumSize: Size(isWide ? 36 : 32, isWide ? 36 : 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            );

            final resolvedWideSkipLabel = widget.skipIntroLabel ?? '跳过片头 +85s';
            final resolvedCompactSkipLabel =
                RegExp(
                  r'\+\d+s$',
                ).firstMatch(resolvedWideSkipLabel)?.group(0) ??
                (widget.skipIntroLabel == '跳过片头' ? '跳过' : '+85s');

            final leftCluster = <Widget>[
              IconButton(
                icon: const Icon(Icons.skip_previous_rounded),
                tooltip: '上一集 ([)',
                onPressed: widget.onPreviousEpisode,
              ),
              const SizedBox(width: 2),
              Material(
                color: Colors.white.withValues(alpha: 0.16),
                shape: const CircleBorder(),
                child: IconButton(
                  key: const Key('play-pause-button'),
                  icon: Icon(
                    widget.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: isWide ? 22 : 20,
                  ),
                  tooltip: widget.isPlaying ? '暂停' : '播放',
                  onPressed: widget.onPlayPause,
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                icon: const Icon(Icons.skip_next_rounded),
                tooltip: '下一集 (])',
                onPressed: widget.onNextEpisode,
              ),
              if (widget.showVolumeControl) ...[
                const SizedBox(width: 2),
                _buildVolumeControl(isWide: isWide),
              ],
              const SizedBox(width: 4),
              Tooltip(
                message: '$resolvedWideSkipLabel (S)',
                child: TextButton(
                  key: const Key('skip-intro-button'),
                  onPressed: widget.onSkipIntro,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white38,
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    padding: EdgeInsets.symmetric(
                      horizontal: isWide ? 10 : 7,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 30),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    isWide ? resolvedWideSkipLabel : resolvedCompactSkipLabel,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ];

            final rightCluster = <Widget>[
              PopupMenuButton<double>(
                key: const Key('speed-pill-button'),
                tooltip: '播放速度',
                position: PopupMenuPosition.over,
                onOpened: () => widget.onMoreMenuVisibilityChanged?.call(true),
                onCanceled: () =>
                    widget.onMoreMenuVisibilityChanged?.call(false),
                onSelected: (speed) {
                  widget.onMoreMenuVisibilityChanged?.call(false);
                  widget.onSpeedSelected(speed);
                },
                itemBuilder: (context) => [
                  for (final speed in widget.speedOptions)
                    PopupMenuItem<double>(
                      value: speed,
                      child: Text('${speed}x'),
                    ),
                ],
                child: Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${widget.currentSpeed}x',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _buildLabeledPill(
                buttonKey: const Key('track-pill-button'),
                icon: Icons.subtitles_outlined,
                label: '字幕',
                tooltip: '字幕/音轨',
                showLabel: isWide,
                onPressed: widget.onTrackSwitch,
              ),
              if (widget.onLineSwitch != null) ...[
                const SizedBox(width: 6),
                _buildLabeledPill(
                  buttonKey: const Key('line-pill-button'),
                  icon: Icons.alt_route_rounded,
                  label: '线路',
                  tooltip: '切换线路',
                  showLabel: isWide,
                  onPressed: widget.onLineSwitch,
                ),
              ],
              const SizedBox(width: 6),
              _buildLabeledPill(
                buttonKey: const Key('drawer-pill-button'),
                icon: Icons.playlist_play_rounded,
                label: '选集',
                tooltip: '选集',
                showLabel: isWide,
                onPressed: widget.onDrawerToggle,
              ),
              const SizedBox(width: 8),
              Container(width: 1, height: 18, color: Colors.white24),
              const SizedBox(width: 8),
              _buildMoreMenuButton(),
              const SizedBox(width: 4),
              if (widget.onToggleMiniPlayer != null) ...[
                IconButton(
                  key: const Key('mini-player-button'),
                  icon: Icon(
                    Icons.picture_in_picture_alt_rounded,
                    color: widget.isMiniPlayer
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  tooltip: '小窗置顶 (P)',
                  onPressed: widget.onToggleMiniPlayer,
                ),
                const SizedBox(width: 2),
              ],
              IconButton(
                key: const Key('fullscreen-button'),
                icon: Icon(
                  widget.isFullscreen
                      ? Icons.fullscreen_exit
                      : Icons.fullscreen,
                ),
                tooltip: widget.isFullscreen ? '退出全屏' : '全屏',
                onPressed: widget.onFullscreenToggle,
              ),
            ];

            return IconButtonTheme(
              data: IconButtonThemeData(style: iconButtonStyle),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        _formatDuration(widget.position),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            trackShape: SkipSegmentSliderTrackShape(
                              segments: widget.skipSegments,
                              duration: widget.duration,
                            ),
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 12,
                            ),
                          ),
                          child: Slider(
                            value: sliderValue,
                            max: sliderMax,
                            onChanged: durationMs > 0
                                ? (value) => widget.onSeek(
                                    Duration(milliseconds: value.round()),
                                  )
                                : null,
                          ),
                        ),
                      ),
                      Text(
                        _formatDuration(widget.duration),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  if (isCompactScroll)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ...leftCluster,
                          const SizedBox(width: 12),
                          ...rightCluster,
                        ],
                      ),
                    )
                  else
                    Row(
                      children: [
                        ...leftCluster,
                        const Spacer(),
                        ...rightCluster,
                      ],
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
