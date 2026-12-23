// lib/domain/play/skip_prompt_engine.dart
import 'package:animeko_flutter/domain/play/skip_segment.dart';

class ActiveSkipPrompt {
  const ActiveSkipPrompt({
    required this.segment,
    required this.action,
    required this.isVisible,
  });

  final SkipSegment segment;
  final SkipAction action;
  final bool isVisible;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActiveSkipPrompt &&
          segment == other.segment &&
          action == other.action &&
          isVisible == other.isVisible;

  @override
  int get hashCode => Object.hash(segment, action, isVisible);
}

class UndoSkipBanner {
  const UndoSkipBanner({
    required this.segment,
    required this.originPosition,
    required this.expiresAt,
  });

  final SkipSegment segment;
  final Duration originPosition;
  final DateTime expiresAt;

  String get message =>
      segment.kind == SkipSegmentKind.opening ? '已自动跳过片头' : '已自动跳过片尾';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UndoSkipBanner &&
          segment == other.segment &&
          originPosition == other.originPosition &&
          expiresAt == other.expiresAt;

  @override
  int get hashCode => Object.hash(segment, originPosition, expiresAt);
}

class SkipTickOutcome {
  const SkipTickOutcome({this.immediateCommand, this.prompt, this.undoBanner});

  final SkipAction? immediateCommand;
  final ActiveSkipPrompt? prompt;
  final UndoSkipBanner? undoBanner;
}

class SkipPromptEngine {
  SkipPromptEngine({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const Duration _tailBuffer = Duration(seconds: 3);
  static const Duration _naturalEntryWindow = Duration(seconds: 4);
  static const Duration _promptVisibleWindow = Duration(seconds: 8);
  static const Duration _undoVisibleWindow = Duration(seconds: 5);

  final DateTime Function() _now;

  Duration? _lastPosition;
  Duration? _unmatchedSeekTarget;
  String? _enteredSegmentId;
  DateTime? _enteredAt;
  bool _manualEntry = false;
  bool _pendingUserSeek = false;
  final Set<String> _dismissedIds = <String>{};
  final Set<String> _autoSkippedIds = <String>{};
  UndoSkipBanner? _undoBanner;

  void reset() {
    _lastPosition = null;
    _unmatchedSeekTarget = null;
    _enteredSegmentId = null;
    _enteredAt = null;
    _manualEntry = false;
    _pendingUserSeek = false;
    _dismissedIds.clear();
    _autoSkippedIds.clear();
    _undoBanner = null;
  }

  void onUserSeek(Duration target) {
    _pendingUserSeek = true;
    _unmatchedSeekTarget = target;
    _lastPosition = target;
  }

  void dismiss(String segmentId) {
    _dismissedIds.add(segmentId);
  }

  void expireUndoBanner([UndoSkipBanner? banner]) {
    if (_undoBanner == null) return;
    if (banner == null ||
        _undoBanner == banner ||
        !_now().isBefore(_undoBanner!.expiresAt)) {
      _undoBanner = null;
    }
  }

  SkipAction? undo() {
    final banner = _undoBanner;
    if (banner == null) return null;
    _undoBanner = null;
    if (!_now().isBefore(banner.expiresAt)) return null;
    _dismissedIds.add(banner.segment.id);
    _pendingUserSeek = true;
    _unmatchedSeekTarget = banner.originPosition;
    return SkipAction.seekTo(banner.originPosition, label: '撤销');
  }

  SkipTickOutcome onPositionTick({
    required Duration position,
    required Duration duration,
    required EpisodeSkipPlan plan,
    required bool autoSkipOp,
    required bool autoSkipEd,
    required bool autoPlayNext,
    required bool hasNextEpisode,
    required bool isCasting,
    required bool controlsVisible,
  }) {
    final now = _now();
    if (_undoBanner != null && !now.isBefore(_undoBanner!.expiresAt)) {
      _undoBanner = null;
    }

    final jumpedAbruptly =
        _lastPosition != null &&
        (position - _lastPosition!).abs() > _naturalEntryWindow;
    final wasUserSeek = _pendingUserSeek || jumpedAbruptly;
    _pendingUserSeek = false;
    _lastPosition = position;

    if (_unmatchedSeekTarget != null &&
        (position - _unmatchedSeekTarget!).abs() > _naturalEntryWindow) {
      _unmatchedSeekTarget = null;
    }

    final activeSegment = _findActivePromptableSegment(position, plan);
    if (activeSegment == null) {
      _enteredSegmentId = null;
      _enteredAt = null;
      _manualEntry = false;
      return SkipTickOutcome(undoBanner: _undoBanner);
    }

    final seekTargetInActiveSegment =
        _unmatchedSeekTarget != null &&
        _unmatchedSeekTarget! >= activeSegment.start &&
        _unmatchedSeekTarget! < activeSegment.end - _tailBuffer;
    _unmatchedSeekTarget = null;

    if (_enteredSegmentId != activeSegment.id) {
      _enteredSegmentId = activeSegment.id;
      _enteredAt = now;
      final inHeadWindow =
          position <= activeSegment.start + _naturalEntryWindow;
      _manualEntry = wasUserSeek || seekTargetInActiveSegment || !inHeadWindow;
    } else if (wasUserSeek || seekTargetInActiveSegment) {
      _manualEntry = true;
    }

    if (_dismissedIds.contains(activeSegment.id)) {
      return SkipTickOutcome(undoBanner: _undoBanner);
    }

    final autoEnabledForKind = switch (activeSegment.kind) {
      SkipSegmentKind.opening => autoSkipOp,
      SkipSegmentKind.ending => autoSkipEd,
      SkipSegmentKind.recap => false,
    };

    final shouldAutoSkip =
        autoEnabledForKind &&
        activeSegment.canAutoSkip &&
        !isCasting &&
        !_manualEntry &&
        !_autoSkippedIds.contains(activeSegment.id) &&
        position <= activeSegment.start + _naturalEntryWindow;

    if (shouldAutoSkip) {
      _autoSkippedIds.add(activeSegment.id);
      var command = plan.resolveActionFor(
        activeSegment,
        duration: duration,
        hasNextEpisode: hasNextEpisode,
      );
      if (command.type == SkipActionType.nextEpisode && !autoPlayNext) {
        command = SkipAction.seekTo(activeSegment.end, label: '跳过片尾');
      }
      _undoBanner = UndoSkipBanner(
        segment: activeSegment,
        originPosition: position,
        expiresAt: now.add(_undoVisibleWindow),
      );
      return SkipTickOutcome(
        immediateCommand: command,
        undoBanner: _undoBanner,
      );
    }

    final action = plan.resolveActionFor(
      activeSegment,
      duration: duration,
      hasNextEpisode: hasNextEpisode,
    );
    final withinInitialWindow =
        _enteredAt != null &&
        now.isBefore(_enteredAt!.add(_promptVisibleWindow));
    final isVisible = controlsVisible || withinInitialWindow;

    return SkipTickOutcome(
      prompt: ActiveSkipPrompt(
        segment: activeSegment,
        action: action,
        isVisible: isVisible,
      ),
      undoBanner: _undoBanner,
    );
  }

  SkipSegment? _findActivePromptableSegment(
    Duration position,
    EpisodeSkipPlan plan,
  ) {
    for (final segment in plan.segments) {
      if (segment.kind != SkipSegmentKind.opening &&
          segment.kind != SkipSegmentKind.ending) {
        continue;
      }
      final activeEnd = segment.end - _tailBuffer;
      if (activeEnd <= segment.start) continue;
      if (position >= segment.start && position < activeEnd) {
        return segment;
      }
    }
    return null;
  }
}
