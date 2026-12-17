// lib/ui/player/player_bottom_bar.dart
import 'dart:async';

import 'package:flutter/material.dart';

import '../download/download_badge_button.dart';

/// Custom bottom bar for [PlayerScreen], providing full playback transport,
/// episode navigation, intro skip (+85s), hover/popup volume control,
/// playback speed, subtitle/audio track switching, aspect ratio cycling,
/// download status, line switching, episode drawer, and fullscreen toggle.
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
    required this.downloadState,
    required this.downloadActiveCount,
    required this.onDownloadTap,
    this.onLineSwitch,
    required this.onDrawerToggle,
    required this.onFullscreenToggle,
    required this.isFullscreen,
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
  final DownloadButtonState downloadState;
  final int downloadActiveCount;
  final VoidCallback onDownloadTap;
  final VoidCallback? onLineSwitch;
  final VoidCallback onDrawerToggle;
  final VoidCallback onFullscreenToggle;
  final bool isFullscreen;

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
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  IconData _volumeIcon(double effectiveVolume) {
    if (widget.isMuted || effectiveVolume <= 0) {
      return Icons.volume_off;
    }
    if (effectiveVolume < 50) {
      return Icons.volume_down;
    }
    return Icons.volume_up;
  }

  IconData _fitIcon(BoxFit fit) => switch (fit) {
    BoxFit.cover => Icons.crop_free,
    BoxFit.fill => Icons.settings_overscan,
    _ => Icons.aspect_ratio_rounded,
  };

  Widget _buildVolumeSlider(double effectiveVolume) {
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      ),
      child: SizedBox(
        width: 88,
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

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;
    final sliderMax = durationMs > 0 ? durationMs.toDouble() : 1.0;
    final sliderValue = durationMs > 0
        ? widget.position.inMilliseconds.clamp(0, durationMs).toDouble()
        : 0.0;

    return Container(
      color: Colors.black54,
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 720;
            final isUltraCompact = constraints.maxWidth < 430;
            final iconButtonStyle = IconButton.styleFrom(
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white38,
              padding: EdgeInsets.all(isWide ? 7 : 5),
              minimumSize: Size(isWide ? 38 : 32, isWide ? 38 : 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            );

            final leftCluster = <Widget>[
              IconButton(
                icon: const Icon(Icons.skip_previous_rounded),
                tooltip: '上一集 ([)',
                onPressed: widget.onPreviousEpisode,
              ),
              IconButton(
                icon: Icon(widget.isPlaying ? Icons.pause : Icons.play_arrow),
                tooltip: widget.isPlaying ? '暂停' : '播放',
                onPressed: widget.onPlayPause,
              ),
              IconButton(
                icon: const Icon(Icons.skip_next_rounded),
                tooltip: '下一集 (])',
                onPressed: widget.onNextEpisode,
              ),
              Tooltip(
                message: '跳过片头 +85s (S)',
                child: TextButton(
                  key: const Key('skip-intro-button'),
                  onPressed: widget.onSkipIntro,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white38,
                    padding: EdgeInsets.symmetric(
                      horizontal: isWide ? 8 : 6,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    isWide ? '跳过片头 +85s' : '+85s',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (widget.showVolumeControl) _buildVolumeControl(isWide: isWide),
            ];

            final rightCluster = <Widget>[
              PopupMenuButton<double>(
                tooltip: '播放速度',
                onSelected: widget.onSpeedSelected,
                itemBuilder: (context) => [
                  for (final speed in widget.speedOptions)
                    PopupMenuItem<double>(
                      value: speed,
                      child: Text('${speed}x'),
                    ),
                ],
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: isWide ? 8 : 5),
                  child: Text(
                    '${widget.currentSpeed}x',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.subtitles_outlined),
                tooltip: '字幕/音轨',
                onPressed: widget.onTrackSwitch,
              ),
              IconButton(
                key: const Key('video-fit-button'),
                icon: Icon(_fitIcon(widget.videoFit)),
                tooltip: '画面比例: ${PlayerBottomBar.fitLabel(widget.videoFit)}',
                onPressed: widget.onVideoFitToggle,
              ),
              DownloadBadgeButton(
                downloadState: widget.downloadState,
                activeCount: widget.downloadActiveCount,
                onTap: widget.onDownloadTap,
                iconColor: Colors.white,
              ),
              IconButton(
                icon: const Icon(Icons.alt_route),
                tooltip: '线路',
                onPressed: widget.onLineSwitch,
              ),
              IconButton(
                icon: const Icon(Icons.playlist_play),
                tooltip: '选集',
                onPressed: widget.onDrawerToggle,
              ),
              IconButton(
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
                            trackHeight: 3,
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
                  if (isUltraCompact)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ...leftCluster,
                          const SizedBox(width: 8),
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
