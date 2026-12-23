// lib/ui/player/skip_segment_overlay_pill.dart
import 'package:animeko_flutter/domain/play/skip_prompt_engine.dart';
import 'package:flutter/material.dart';

class SkipSegmentOverlayPill extends StatelessWidget {
  const SkipSegmentOverlayPill({
    super.key,
    this.prompt,
    this.undoBanner,
    required this.onSkip,
    required this.onDismiss,
    required this.onUndo,
  });

  final ActiveSkipPrompt? prompt;
  final UndoSkipBanner? undoBanner;
  final VoidCallback onSkip;
  final VoidCallback onDismiss;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    if (undoBanner != null) {
      return Material(
        key: const Key('skip-undo-pill'),
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.only(left: 14, right: 6, top: 4, bottom: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.fast_forward_rounded,
                size: 16,
                color: Colors.white70,
              ),
              const SizedBox(width: 6),
              Text(
                undoBanner!.message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                key: const Key('skip-undo-button'),
                onPressed: onUndo,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFFFCA28),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  '撤销',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final active = prompt;
    if (active == null || !active.isVisible) {
      return const SizedBox.shrink();
    }

    return Material(
      key: const Key('skip-segment-pill'),
      color: Colors.black.withValues(alpha: 0.78),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onSkip,
            child: Padding(
              padding: const EdgeInsets.only(
                left: 14,
                right: 10,
                top: 8,
                bottom: 8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.fast_forward_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    active.action.label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            width: 1,
            height: 18,
            color: Colors.white.withValues(alpha: 0.18),
          ),
          InkWell(
            key: const Key('skip-segment-dismiss'),
            onTap: onDismiss,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Icon(Icons.close_rounded, size: 16, color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}
