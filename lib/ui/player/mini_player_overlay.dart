import 'package:flutter/material.dart';

/// Compact hover- and tap-reveal HUD overlay for the borderless floating
/// macOS mini-player window (`420x236` default, down to `280x158` minimum).
class MiniPlayerOverlay extends StatefulWidget {
  const MiniPlayerOverlay({
    super.key,
    required this.title,
    required this.isPlaying,
    required this.position,
    required this.duration,
    required this.onTogglePlayPause,
    required this.onNextEpisode,
    required this.onExitMiniPlayer,
    required this.onClosePlayer,
    this.onDragStart,
  });

  final String title;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final VoidCallback onTogglePlayPause;
  final VoidCallback? onNextEpisode;
  final VoidCallback onExitMiniPlayer;
  final VoidCallback onClosePlayer;
  final VoidCallback? onDragStart;

  @override
  State<MiniPlayerOverlay> createState() => _MiniPlayerOverlayState();
}

class _MiniPlayerOverlayState extends State<MiniPlayerOverlay> {
  bool _isHovered = false;
  bool _isTapRevealed = false;

  bool get _controlsVisible => _isHovered || _isTapRevealed;

  double get _progress {
    final totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (widget.position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  void _setHovered(bool hovered) {
    if (_isHovered == hovered) return;
    setState(() {
      _isHovered = hovered;
    });
  }

  void _handleMouseExit() {
    if (!_isHovered && !_isTapRevealed) return;
    setState(() {
      _isHovered = false;
      _isTapRevealed = false;
    });
  }

  void _toggleTapReveal() {
    setState(() {
      _isTapRevealed = !_isTapRevealed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;

    return MouseRegion(
      key: const Key('mini-player-overlay'),
      onEnter: (_) => _setHovered(true),
      onHover: (_) => _setHovered(true),
      onExit: (_) => _handleMouseExit(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggleTapReveal,
            onPanStart: (_) => widget.onDragStart?.call(),
            child: const SizedBox.expand(),
          ),
          IgnorePointer(
            ignoring: !_controlsVisible,
            child: AnimatedOpacity(
              opacity: _controlsVisible ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xB8000000),
                            Color(0x3D000000),
                            Color(0x66000000),
                          ],
                          stops: [0.0, 0.55, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: IgnorePointer(
                              child: Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  shadows: [
                                    Shadow(
                                      blurRadius: 4,
                                      color: Colors.black87,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _MiniCircleIconButton(
                            buttonKey: const Key('mini-player-restore-button'),
                            icon: Icons.open_in_full_rounded,
                            tooltip: '退出小窗',
                            diameter: 30,
                            iconSize: 16,
                            backgroundAlpha: 0.45,
                            onPressed: widget.onExitMiniPlayer,
                          ),
                          const SizedBox(width: 6),
                          _MiniCircleIconButton(
                            buttonKey: const Key('mini-player-close-button'),
                            icon: Icons.close_rounded,
                            tooltip: '关闭播放',
                            diameter: 30,
                            iconSize: 17,
                            backgroundAlpha: 0.45,
                            onPressed: widget.onClosePlayer,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MiniCircleIconButton(
                          buttonKey: const Key('mini-player-play-pause-button'),
                          icon: widget.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          tooltip: widget.isPlaying ? '暂停' : '播放',
                          diameter: 44,
                          iconSize: 26,
                          backgroundAlpha: 0.56,
                          onPressed: widget.onTogglePlayPause,
                        ),
                        if (widget.onNextEpisode != null) ...[
                          const SizedBox(width: 12),
                          _MiniCircleIconButton(
                            buttonKey: const Key('mini-player-next-button'),
                            icon: Icons.skip_next_rounded,
                            tooltip: '下一集',
                            diameter: 36,
                            iconSize: 20,
                            backgroundAlpha: 0.48,
                            onPressed: widget.onNextEpisode!,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: SizedBox(
                height: 3,
                child: LinearProgressIndicator(
                  value: _progress,
                  minHeight: 3,
                  backgroundColor: Colors.white.withValues(alpha: 0.22),
                  valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniCircleIconButton extends StatelessWidget {
  const _MiniCircleIconButton({
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.diameter,
    required this.iconSize,
    required this.backgroundAlpha,
    required this.onPressed,
  });

  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final double diameter;
  final double iconSize;
  final double backgroundAlpha;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: backgroundAlpha),
      shape: CircleBorder(
        side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
      ),
      clipBehavior: Clip.antiAlias,
      child: IconButton(
        key: buttonKey,
        onPressed: onPressed,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: diameter, height: diameter),
        visualDensity: VisualDensity.compact,
        icon: Icon(icon, size: iconSize, color: Colors.white),
      ),
    );
  }
}
