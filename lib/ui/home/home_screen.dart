// lib/ui/home/home_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_spacing.dart';
import '../../domain/auth/auth_controller.dart';
import '../../domain/auth/auth_state.dart';
import '../../domain/download/download_queue_controller.dart';
import '../../domain/home/home_recommendations_controller.dart';
import '../../domain/home/trending_controller.dart';
import '../../domain/subject_card.dart';
import '../common/anime_cover_card.dart';
import '../common/app_action_bar.dart';
import '../common/error_retry_view.dart';
import '../common/login_prompt_view.dart';
import '../download/download_badge_button.dart';
import '../download/download_panel.dart';
import '../subject/subject_navigation.dart';
import 'continue_watching_section.dart';
import 'trending_carousel.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _loadingMore = false;
  bool _loadMoreFailed = false;
  int _historyRefreshVersion = 0;

  Future<void> _loadMore() async {
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
    });
    try {
      await ref.read(homeRecommendationsControllerProvider.notifier).loadMore();
    } catch (_) {
      if (mounted) setState(() => _loadMoreFailed = true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  /// Refreshes all home page content: the trending carousel and (if signed
  /// in) the recommendations list, which resets pagination back to page 1
  /// since [HomeRecommendationsController.build] always requests offset: 0.
  void _refresh() {
    ref.invalidate(trendingProvider);
    if (ref.read(authControllerProvider) is AuthAuthenticated) {
      ref.invalidate(homeRecommendationsControllerProvider);
    }
    setState(() {
      _loadingMore = false;
      _loadMoreFailed = false;
      _historyRefreshVersion++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final trending = ref.watch(trendingProvider);
    // "为你推荐" calls an auth-jwt-gated endpoint (see
    // `home_recommendations_api.dart`), so guests can't fetch real
    // recommendations. Matching the original Animeko app's behavior, the
    // section heading still shows, but a login prompt replaces the grid
    // instead of a doomed-to-401 request. Avoid watching the provider at
    // all when signed out.
    final isAuthenticated =
        ref.watch(authControllerProvider) is AuthAuthenticated;
    final recommendations = isAuthenticated
        ? ref.watch(homeRecommendationsControllerProvider)
        : null;
    final padding = pagePadding(context);
    final width = MediaQuery.of(context).size.width;

    return Scaffold(
      body: NotificationListener<ScrollEndNotification>(
        onNotification: (notification) {
          // `notification.depth == 0` restricts this to scroll-end events
          // from this listener's own nearest Scrollable (the
          // CustomScrollView below). Notifications that bubbled up from a
          // nested Scrollable further down the tree -- e.g. TrendingCarousel's
          // own horizontal CarouselView, whether dragged by the user or
          // auto-advanced by its internal timer -- arrive with depth >= 1
          // and must be ignored: their metrics describe the carousel's own
          // scroll position, not the user's position in this vertical grid.
          if (notification.depth != 0) return false;
          final page = recommendations?.value;
          final metrics = notification.metrics;
          if (page != null &&
              page.hasMore &&
              !_loadingMore &&
              metrics.pixels >= metrics.maxScrollExtent - 40) {
            _loadMore();
          }
          return false;
        },
        child: CustomScrollView(
          slivers: [
            _CollapsingHomeAppBar(
              actions: [
                IconButton(
                  key: const Key('home-rankings-button'),
                  icon: const Icon(Icons.emoji_events_outlined),
                  tooltip: '排行榜',
                  onPressed: () => context.push('/rankings'),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: '刷新',
                  onPressed: _refresh,
                ),
                ...buildStandardActions(context),
                Builder(
                  builder: (context) {
                    final queue =
                        ref.watch(downloadQueueControllerProvider).value ??
                        const <String, DownloadQueueItem>{};
                    final activeCount = queue.values
                        .where(
                          (item) =>
                              item.status == DownloadQueueStatus.queued ||
                              item.status == DownloadQueueStatus.downloading,
                        )
                        .length;
                    return DownloadBadgeButton(
                      downloadState: activeCount == 0
                          ? DownloadButtonState.idle
                          : DownloadButtonState.downloading,
                      activeCount: activeCount,
                      onTap: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => SizedBox(
                          height: MediaQuery.of(context).size.height * 0.8,
                          child: const DownloadPanel(subjectId: null),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            SliverToBoxAdapter(
              child: _TrendingSection(
                trending: trending,
                onRetry: () => ref.invalidate(trendingProvider),
              ),
            ),
            SliverToBoxAdapter(
              child: ContinueWatchingSection(
                refreshVersion: _historyRefreshVersion,
              ),
            ),
            const SliverToBoxAdapter(child: _SectionTitle('为你推荐')),
            if (!isAuthenticated)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: LoginPromptView(message: '登录后即可查看推荐内容'),
                ),
              )
            else
              ...recommendations!.when(
                loading: () => const [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
                ],
                error: (error, stack) => [
                  SliverToBoxAdapter(
                    child: ErrorRetryView(
                      message: '加载推荐失败：$error',
                      onRetry: () =>
                          ref.invalidate(homeRecommendationsControllerProvider),
                    ),
                  ),
                ],
                data: (recPage) => [
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: padding),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: _gridColumns(width),
                        // Lowered from 0.55 to reserve extra vertical space for
                        // AnimeCoverCard's title, which now wraps to 2 lines
                        // instead of 1 (see anime_cover_card.dart).
                        childAspectRatio: 0.5,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                      ),
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final card = recPage.items[index];
                        return AnimeCoverCard(
                          imageUrl: card.imageUrl ?? '',
                          title: card.nameCn ?? card.name,
                          onTap: () => openSubjectDetail(context, card),
                        );
                      }, childCount: recPage.items.length),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _RecommendationsFooter(
                      hasMore: recPage.hasMore,
                      loading: _loadingMore,
                      failed: _loadMoreFailed,
                      onRetry: _loadMore,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// At least 3 columns even on narrow phones; scales up on wider screens
/// (design doc: 固定3列，宽屏自适应). Target column width ~130dp.
int _gridColumns(double width) => (width / 130).floor().clamp(3, 8);

/// A [SliverAppBar] whose title shrinks/lightens as the page scrolls,
/// collapsing from a large "hero" title down to a normal toolbar title.
/// Borrowed from Kazumi's `popular_page.dart` (pure Flutter animation, no
/// new dependencies).
class _CollapsingHomeAppBar extends StatelessWidget {
  const _CollapsingHomeAppBar({required this.actions});

  final List<Widget> actions;

  static const _expandedHeight = 120.0;
  static const _expandedFontSize = 28.0;
  static const _collapsedFontSize = 20.0;
  static const _subtitleFontSize = 13.0;
  static const _expandedIconSize = 44.0;
  static const _collapsedIconSize = 24.0;

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      expandedHeight: _expandedHeight,
      stretch: true,
      pinned: true,
      actions: actions,
      flexibleSpace: LayoutBuilder(
        builder: (context, constraints) {
          final t =
              ((constraints.maxHeight - kToolbarHeight) /
                      (_expandedHeight - kToolbarHeight))
                  .clamp(0.0, 1.0);
          final fontSize =
              _collapsedFontSize + (_expandedFontSize - _collapsedFontSize) * t;
          final fontWeight = FontWeight.lerp(
            FontWeight.w600,
            FontWeight.w800,
            t,
          );
          final iconSize =
              _collapsedIconSize + (_expandedIconSize - _collapsedIconSize) * t;
          return FlexibleSpaceBar(
            centerTitle: true,
            titlePadding: const EdgeInsetsDirectional.only(bottom: 16),
            // The header shows the app icon next to the "AniMeow" / "喵番"
            // wordmark, centered as a whole. "AniMeow" is the app's English
            // brand name; "喵番" is its Chinese counterpart, shown as a small
            // subtitle beneath it. Both the icon and the subtitle shrink/fade
            // as the bar collapses (t -> 0) so the collapsed toolbar keeps
            // showing a single compact row, matching the pre-existing
            // collapsed layout.
            title: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Image.asset(
                  'assets/icon/app_icon.png',
                  width: iconSize,
                  height: iconSize,
                ),
                const SizedBox(width: 10),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AniMeow',
                      style: TextStyle(
                        fontSize: fontSize,
                        fontWeight: fontWeight,
                        letterSpacing: -0.5,
                      ),
                    ),
                    if (t > 0.01)
                      Opacity(
                        opacity: t,
                        child: Text(
                          '喵番',
                          style: TextStyle(
                            fontSize: _subtitleFontSize,
                            fontWeight: FontWeight.w400,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(padding, 16, padding, 8),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

class _TrendingSection extends StatelessWidget {
  const _TrendingSection({required this.trending, required this.onRetry});

  final AsyncValue<List<SubjectCard>> trending;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return trending.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, stack) =>
          ErrorRetryView(message: '加载热门番剧失败：$error', onRetry: onRetry),
      data: (cards) {
        if (cards.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionTitle('最近热门'),
            SizedBox(
              height: 220,
              child: TrendingCarousel(
                cards: cards,
                onTap: (card) => openSubjectDetail(context, card),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RecommendationsFooter extends StatelessWidget {
  const _RecommendationsFooter({
    required this.hasMore,
    required this.loading,
    required this.failed,
    required this.onRetry,
  });

  final bool hasMore;
  final bool loading;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (failed) {
      return Center(
        child: TextButton(onPressed: onRetry, child: const Text('加载失败，点击重试')),
      );
    }
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return const SizedBox.shrink();
  }
}
