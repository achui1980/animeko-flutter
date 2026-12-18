import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/play/last_played_episode_storage.dart';
import '../../data/play/watch_history_storage.dart';
import '../../domain/play/subject_episodes_controller.dart';
import '../../domain/subject/continue_watching_controller.dart';
import '../../domain/subject_card.dart';
import '../common/cached_anime_image.dart';
import '../subject/subject_navigation.dart';

class ContinueWatchingSection extends ConsumerStatefulWidget {
  const ContinueWatchingSection({super.key, this.refreshVersion = 0});

  final int refreshVersion;

  @override
  ConsumerState<ContinueWatchingSection> createState() =>
      _ContinueWatchingSectionState();
}

class _ContinueWatchingSectionState
    extends ConsumerState<ContinueWatchingSection> {
  WatchHistoryStorage? _storage;
  List<WatchHistoryEntry> _entries = const [];
  GoRouter? _router;
  String? _lastPath;
  int _loadVersion = 0;
  final _resuming = <int>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (router != _router) {
      _router?.routeInformationProvider.removeListener(_routeChanged);
      _router = router;
      _lastPath = router?.routeInformationProvider.value.uri.path;
      router?.routeInformationProvider.addListener(_routeChanged);
    }
  }

  void _routeChanged() {
    final path = _router?.routeInformationProvider.value.uri.path;
    if (path == '/home' && _lastPath != '/home' && _storage != null) {
      _reload(_storage!);
    }
    _lastPath = path;
  }

  @override
  void didUpdateWidget(covariant ContinueWatchingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion && _storage != null) {
      _reload(_storage!);
    }
  }

  @override
  void dispose() {
    _router?.routeInformationProvider.removeListener(_routeChanged);
    super.dispose();
  }

  Future<void> _reload(WatchHistoryStorage storage) async {
    final version = ++_loadVersion;
    try {
      final entries = await storage.getAll();
      if (mounted && version == _loadVersion) {
        setState(() => _entries = entries.take(12).toList());
      }
    } catch (_) {
      if (mounted && version == _loadVersion) setState(() => _entries = []);
    }
  }

  Future<void> _resume(WatchHistoryEntry entry) async {
    if (!_resuming.add(entry.subjectId)) return;
    try {
      if (entry.bangumiEpisodeId != null) {
        try {
          final storage = await ref.read(
            lastPlayedEpisodeStorageProvider.future,
          );
          await storage.set(entry.subjectId, entry.bangumiEpisodeId!);
          ref.invalidate(continueWatchingProvider(subjectId: entry.subjectId));
        } catch (_) {}
      }
      MergedEpisode? match;
      try {
        final episodes = await ref.read(
          subjectEpisodesControllerProvider(
            subjectId: entry.subjectId,
            subjectName: entry.subjectName,
          ).future,
        );
        for (final episode in episodes) {
          if (episode.title == entry.episodeTitle &&
              episode.sourceId == entry.sourceId) {
            match = episode;
            break;
          }
        }
        if (match == null) {
          for (final episode in episodes) {
            if (episode.title == entry.episodeTitle) {
              match = episode;
              break;
            }
          }
        }
      } catch (_) {}
      if (!mounted) return;
      if (match != null) {
        await context.push(
          '/subject/${entry.subjectId}/play?name=${Uri.encodeComponent(entry.subjectName)}',
          extra: match,
        );
        if (mounted && _storage != null) await _reload(_storage!);
      } else {
        openSubjectDetail(
          context,
          SubjectCard(
            id: entry.subjectId,
            name: entry.subjectName,
            nameCn: entry.subjectName,
            imageUrl: entry.imageUrl,
          ),
        );
      }
    } finally {
      _resuming.remove(entry.subjectId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final storage = ref.watch(watchHistoryStorageProvider).value;
    if (storage != null && !identical(storage, _storage)) {
      _storage = storage;
      _reload(storage);
    }
    if (_entries.isEmpty || storage == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            children: [
              Text('继续观看', style: Theme.of(context).textTheme.titleLarge),
              const Spacer(),
              TextButton(
                onPressed: () =>
                    GoRouter.maybeOf(context)?.go('/collection?tab=history'),
                child: const Text('观看历史'),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 230,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            scrollDirection: Axis.horizontal,
            itemCount: _entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final entry = _entries[index];
              final progress = entry.durationMs > 0
                  ? (entry.positionMs / entry.durationMs).clamp(0.0, 1.0)
                  : 0.0;
              return SizedBox(
                width: 150,
                child: InkWell(
                  onTap: () => _resume(entry),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          SizedBox(
                            width: 150,
                            height: 145,
                            child:
                                entry.imageUrl == null ||
                                    entry.imageUrl!.isEmpty
                                ? const ColoredBox(
                                    color: Colors.black12,
                                    child: Icon(Icons.image),
                                  )
                                : CachedAnimeImage(
                                    imageUrl: entry.imageUrl!,
                                    fit: BoxFit.cover,
                                  ),
                          ),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: IconButton(
                              key: ValueKey(
                                'remove_continue_${entry.subjectId}',
                              ),
                              tooltip: '移除',
                              icon: const Icon(Icons.close),
                              onPressed: () async {
                                await storage.remove(entry.subjectId);
                                await _reload(storage);
                              },
                            ),
                          ),
                        ],
                      ),
                      Text(
                        entry.subjectName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${entry.episodeTitle} · ${(progress * 100).round()}%',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      LinearProgressIndicator(value: progress),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
