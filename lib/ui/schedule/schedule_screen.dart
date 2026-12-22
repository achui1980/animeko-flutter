// lib/ui/schedule/schedule_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_spacing.dart';
import '../../data/subject/collection_type.dart';
import '../../domain/auth/auth_controller.dart';
import '../../domain/auth/auth_state.dart';
import '../../domain/schedule/schedule_controller.dart';
import '../../domain/schedule/schedule_subject_score.dart';
import '../../domain/schedule/season_guide_controller.dart';
import '../../domain/subject/my_collections_controller.dart';
import '../common/anime_cover_card.dart';
import '../common/app_action_bar.dart';
import '../common/error_retry_view.dart';
import '../common/tag_chip.dart';
import '../subject/subject_meta_text.dart';
import '../subject/subject_navigation.dart';
import 'season_guide_view.dart';

enum ScheduleTopTab { weekly, season }

const _weekdayNames = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
const _shortWeekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

const _dayHeaderHeight = 48.0;
const _dayCardsHeight = 260.0;
const _dayEmptyHeight = 72.0;

/// Formats a schedule day's `YYYY-MM-DD` date string as a readable Chinese
/// date, e.g. `2024-01-01` -> `1月1日 星期一`. Falls back to the raw string
/// if it can't be parsed.
String formatScheduleDate(String isoDate) {
  try {
    final date = DateTime.parse(isoDate);
    return '${date.month}月${date.day}日 ${_weekdayNames[date.weekday - 1]}';
  } on FormatException {
    return isoDate;
  }
}

/// Formats a schedule day's `YYYY-MM-DD` date string as a compact Chinese
/// weekday chip label, e.g. `2024-01-01` -> `周一`.
String formatScheduleShortWeekday(String isoDate) {
  try {
    final date = DateTime.parse(isoDate);
    return _shortWeekdayNames[date.weekday - 1];
  } on FormatException {
    return isoDate;
  }
}

String? formatScheduleEpisodeMetadata({
  required String? episodeSort,
  required String? airingTime,
}) {
  final episode = num.tryParse(episodeSort ?? '');
  final time = airingTime == null ? null : DateTime.tryParse(airingTime);
  if (episode == null || !episode.isFinite || time == null || !time.isUtc) {
    return null;
  }

  final local = time.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '第${formatEpisodeNumber(episode)}话 · $hour:$minute';
}

class ScheduleScreen extends ConsumerStatefulWidget {
  const ScheduleScreen({super.key, this.initialTab = ScheduleTopTab.weekly});

  final ScheduleTopTab initialTab;

  @override
  ConsumerState<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends ConsumerState<ScheduleScreen> {
  final _scrollController = ScrollController();

  late ScheduleTopTab _currentTab;
  String? _selectedDate;
  bool _onlyFollowing = false;
  bool _didInitialPositioning = false;
  bool _isAnimatingToDay = false;
  bool _loadingMoreFollowing = false;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab;
  }

  @override
  void didUpdateWidget(covariant ScheduleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _currentTab = widget.initialTab;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    if (!_scrollController.hasClients) {
      _didInitialPositioning = false;
    }
    setState(() {
      _isRefreshing = true;
      _loadingMoreFollowing = false;
    });
    try {
      ref.read(scheduleScoreCacheProvider).clear();
      ref.invalidate(scheduleSubjectScoreProvider);
      final isAuthenticated =
          ref.read(authControllerProvider) is AuthAuthenticated;
      await Future.wait<Object?>([
        ref.refresh(scheduleControllerProvider.future),
        if (isAuthenticated && _onlyFollowing)
          ref.refresh(
            myCollectionsControllerProvider(type: CollectionType.doing).future,
          ),
      ]);
    } catch (_) {
      // Provider state surfaces any load error directly in the UI.
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  double _sectionHeight(ScheduleDay day) {
    return _dayHeaderHeight +
        (day.subjects.isEmpty ? _dayEmptyHeight : _dayCardsHeight);
  }

  double _offsetForDayIndex(List<ScheduleDay> days, int targetIndex) {
    if (targetIndex <= 0) return 0;
    var offset = 0.0;
    final end = targetIndex.clamp(0, days.length);
    for (var i = 0; i < end; i++) {
      offset += _sectionHeight(days[i]);
    }
    return offset;
  }

  int _dayIndexAtOffset(List<ScheduleDay> days, double offset) {
    if (days.isEmpty) return -1;
    var cumulative = 0.0;
    for (var i = 0; i < days.length; i++) {
      final h = _sectionHeight(days[i]);
      if (offset < cumulative + h * 0.6) {
        return i;
      }
      cumulative += h;
    }
    return days.length - 1;
  }

  Future<void> _scrollToDay(List<ScheduleDay> days, int index) async {
    if (index < 0 || index >= days.length) return;
    setState(() {
      _selectedDate = days[index].date;
    });
    if (!_scrollController.hasClients) return;

    final target = _offsetForDayIndex(
      days,
      index,
    ).clamp(0.0, _scrollController.position.maxScrollExtent);

    _isAnimatingToDay = true;
    try {
      await _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _isAnimatingToDay = false;
    }
  }

  void _maybeFetchRemainingFollowingPages(MyCollectionsPage page) {
    if (!page.hasMore || _loadingMoreFollowing) return;
    _loadingMoreFollowing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await ref
            .read(
              myCollectionsControllerProvider(
                type: CollectionType.doing,
              ).notifier,
            )
            .loadMore();
      } catch (_) {
        // Best-effort pagination; keep already loaded pages.
      } finally {
        _loadingMoreFollowing = false;
      }
    });
  }

  void _onToggleOnlyFollowing(bool isAuthenticated, bool nextValue) {
    if (!isAuthenticated) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('请先登录后使用「只看在追」筛选')));
      return;
    }
    setState(() {
      _onlyFollowing = nextValue;
    });
  }

  Future<void> _refreshSeason() async {
    await ref.read(seasonGuideControllerProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context);
    final isSeasonTab = _currentTab == ScheduleTopTab.season;

    final daysAsync = isSeasonTab
        ? null
        : ref.watch(scheduleControllerProvider);
    final seasonAsync = isSeasonTab
        ? ref.watch(seasonGuideControllerProvider)
        : null;
    final isAuthenticated = isSeasonTab
        ? false
        : ref.watch(authControllerProvider) is AuthAuthenticated;
    final effectiveOnlyFollowing = isAuthenticated && _onlyFollowing;
    final doingCollectionsAsync = effectiveOnlyFollowing
        ? ref.watch(myCollectionsControllerProvider(type: CollectionType.doing))
        : null;

    final isBusy = isSeasonTab
        ? (seasonAsync != null &&
              seasonAsync.isLoading &&
              !seasonAsync.hasValue &&
              !seasonAsync.hasError)
        : (_isRefreshing ||
              (daysAsync != null &&
                  daysAsync.isLoading &&
                  !daysAsync.hasValue &&
                  !daysAsync.hasError));

    return Scaffold(
      appBar: AppBar(
        title: const Text('追番日历'),
        actions: [
          IconButton(
            key: const Key('schedule-rankings-button'),
            icon: const Icon(Icons.emoji_events_outlined),
            tooltip: '动画排行榜',
            onPressed: () => context.push('/rankings'),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: isBusy
                ? null
                : (isSeasonTab ? _refreshSeason : _refresh),
          ),
          ...buildStandardActions(context),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(padding, 8, padding, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<ScheduleTopTab>(
                key: const Key('schedule-mode-switcher'),
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment<ScheduleTopTab>(
                    value: ScheduleTopTab.weekly,
                    icon: Icon(Icons.calendar_view_week_outlined, size: 18),
                    label: Text('周播时间表'),
                  ),
                  ButtonSegment<ScheduleTopTab>(
                    value: ScheduleTopTab.season,
                    icon: Icon(Icons.auto_awesome_mosaic_outlined, size: 18),
                    label: Text('季度新番'),
                  ),
                ],
                selected: {_currentTab},
                onSelectionChanged: (selection) {
                  setState(() {
                    _currentTab = selection.first;
                  });
                },
              ),
            ),
          ),
          Expanded(
            child: isSeasonTab
                ? const SeasonGuideView()
                : daysAsync!.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, _) => ErrorRetryView(
                      message: '加载新番时间表失败：$error',
                      onRetry: _refresh,
                    ),
                    data: (rawDays) {
                      final today = todayDateString(DateTime.now());
                      final todayIndex = rawDays.indexWhere(
                        (d) => d.date == today,
                      );
                      final hasToday = todayIndex >= 0;

                      List<ScheduleDay> displayDays = rawDays;
                      if (effectiveOnlyFollowing &&
                          doingCollectionsAsync != null) {
                        if (doingCollectionsAsync case AsyncData(
                          :final value,
                        )) {
                          _maybeFetchRemainingFollowingPages(value);
                          final followingIds = {
                            for (final item in value.items) item.subjectId,
                          };
                          displayDays = filterScheduleDaysByFollowing(
                            rawDays,
                            followingIds,
                          );
                        }
                      }

                      final String? selectedDate;
                      if (_selectedDate != null &&
                          displayDays.any((d) => d.date == _selectedDate)) {
                        selectedDate = _selectedDate;
                      } else if (hasToday) {
                        selectedDate = today;
                      } else if (displayDays.isNotEmpty) {
                        selectedDate = displayDays.first.date;
                      } else {
                        selectedDate = null;
                      }

                      if (!_didInitialPositioning && displayDays.isNotEmpty) {
                        _didInitialPositioning = true;
                        final initialIndex = resolveInitialScheduleDayIndex(
                          displayDays,
                          today,
                        );
                        if (initialIndex > 0) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (!mounted || !_scrollController.hasClients) {
                              return;
                            }
                            final target =
                                _offsetForDayIndex(
                                  displayDays,
                                  initialIndex,
                                ).clamp(
                                  0.0,
                                  _scrollController.position.maxScrollExtent,
                                );
                            _scrollController.jumpTo(target);
                          });
                        }
                      }

                      final showJumpToday =
                          hasToday &&
                          selectedDate != null &&
                          selectedDate != today;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_isRefreshing)
                            const LinearProgressIndicator(minHeight: 2),
                          _buildTopControlBar(
                            context: context,
                            padding: padding,
                            days: displayDays,
                            selectedDate: selectedDate,
                            todayIndex: todayIndex,
                            showJumpToday: showJumpToday,
                            isAuthenticated: isAuthenticated,
                            effectiveOnlyFollowing: effectiveOnlyFollowing,
                          ),
                          Expanded(
                            child: _buildScheduleBody(
                              context: context,
                              padding: padding,
                              today: today,
                              displayDays: displayDays,
                              effectiveOnlyFollowing: effectiveOnlyFollowing,
                              doingCollectionsAsync: doingCollectionsAsync,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopControlBar({
    required BuildContext context,
    required double padding,
    required List<ScheduleDay> days,
    required String? selectedDate,
    required int todayIndex,
    required bool showJumpToday,
    required bool isAuthenticated,
    required bool effectiveOnlyFollowing,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(padding, 8, padding, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilterChip(
              key: const Key('schedule_only_following_chip'),
              avatar: isAuthenticated
                  ? null
                  : Icon(
                      Icons.lock_outline,
                      size: 16,
                      color: Theme.of(context).colorScheme.outline,
                    ),
              tooltip: isAuthenticated ? null : '请先登录后筛选在追番剧',
              label: const Text('只看在追'),
              selected: effectiveOnlyFollowing,
              onSelected: (selected) =>
                  _onToggleOnlyFollowing(isAuthenticated, selected),
            ),
            if (showJumpToday) ...[
              const SizedBox(width: 8),
              ActionChip(
                key: const Key('schedule_jump_today_button'),
                avatar: const Icon(Icons.today, size: 16),
                label: const Text('回到今天'),
                onPressed: () => _scrollToDay(days, todayIndex),
              ),
            ],
            if (days.isNotEmpty) ...[
              const SizedBox(width: 12),
              for (var i = 0; i < days.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(formatScheduleShortWeekday(days[i].date)),
                    selected: days[i].date == selectedDate,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _scrollToDay(days, i),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildScheduleBody({
    required BuildContext context,
    required double padding,
    required String today,
    required List<ScheduleDay> displayDays,
    required bool effectiveOnlyFollowing,
    required AsyncValue<MyCollectionsPage>? doingCollectionsAsync,
  }) {
    if (effectiveOnlyFollowing && doingCollectionsAsync != null) {
      if (doingCollectionsAsync.isLoading && !doingCollectionsAsync.hasValue) {
        return const Center(child: CircularProgressIndicator());
      }
      if (doingCollectionsAsync.hasError && !doingCollectionsAsync.hasValue) {
        return ErrorRetryView(
          message: '加载在追列表失败：${doingCollectionsAsync.error}',
          onRetry: () => ref.invalidate(
            myCollectionsControllerProvider(type: CollectionType.doing),
          ),
        );
      }
      if (displayDays.isNotEmpty &&
          displayDays.every((day) => day.subjects.isEmpty)) {
        return RefreshIndicator(
          onRefresh: _refresh,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: SizedBox(
                height: constraints.maxHeight,
                child: Center(
                  child: Text(
                    '当前时间表中暂无你在追的番剧',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (notification) {
          if (!_isAnimatingToDay &&
              notification.depth == 0 &&
              notification.metrics.axis == Axis.vertical &&
              notification.dragDetails != null) {
            final index = _dayIndexAtOffset(
              displayDays,
              notification.metrics.pixels,
            );
            if (index >= 0) {
              final nextDate = displayDays[index].date;
              if (nextDate != _selectedDate) {
                setState(() {
                  _selectedDate = nextDate;
                });
              }
            }
          }
          return false;
        },
        child: ListView.builder(
          key: const Key('schedule_day_list'),
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 16),
          itemCount: displayDays.length,
          itemBuilder: (context, index) {
            final day = displayDays[index];
            final isToday = day.date == today;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: _dayHeaderHeight,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: padding),
                    child: Row(
                      children: [
                        Text(
                          formatScheduleDate(day.date),
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                        if (isToday) ...[
                          const SizedBox(width: 8),
                          const TagChip(label: '今天'),
                        ],
                      ],
                    ),
                  ),
                ),
                if (day.subjects.isEmpty)
                  SizedBox(
                    height: _dayEmptyHeight,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: padding),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          effectiveOnlyFollowing ? '当日暂无在追番剧更新' : '当日暂无番剧更新',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ),
                  )
                else
                  SizedBox(
                    height: _dayCardsHeight,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: padding),
                      itemCount: day.subjects.length,
                      itemBuilder: (context, subjectIndex) {
                        final card = day.subjects[subjectIndex];
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: SizedBox(
                            width: 120,
                            child: Consumer(
                              builder: (context, ref, child) {
                                final scoreBadge = card.id == null
                                    ? null
                                    : switch (ref.watch(
                                        scheduleSubjectScoreProvider(card.id!),
                                      )) {
                                        AsyncData(
                                          :final value,
                                          isLoading: false,
                                        ) =>
                                          value,
                                        AsyncData() ||
                                        AsyncLoading() ||
                                        AsyncError() => null,
                                      };
                                return AnimeCoverCard(
                                  imageUrl: card.imageUrl ?? '',
                                  title: card.nameCn ?? card.name,
                                  subtitle: formatScheduleEpisodeMetadata(
                                    episodeSort: card.episodeSort,
                                    airingTime: card.airingTime,
                                  ),
                                  scoreBadge: scoreBadge,
                                  onTap: () => openSubjectDetail(context, card),
                                );
                              },
                            ),
                          ),
                        );
                      },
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
