import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/media_source_preferences_storage.dart';
import '../../platform/platform_info.dart';

class MediaSourceManagementSheet extends ConsumerStatefulWidget {
  const MediaSourceManagementSheet({super.key, this.pingSource});
  final Future<int?> Function(String sourceId)? pingSource;

  @override
  ConsumerState<MediaSourceManagementSheet> createState() =>
      _MediaSourceManagementSheetState();
}

class _MediaSourceManagementSheetState
    extends ConsumerState<MediaSourceManagementSheet> {
  final _latencies = <String, int?>{};
  bool _pinging = false;

  Future<int?> _ping(MediaSourceDescriptor source) async {
    final custom = widget.pingSource;
    if (custom != null) {
      return custom(source.id).timeout(const Duration(seconds: 5));
    }
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ),
    );
    final stopwatch = Stopwatch()..start();
    try {
      try {
        await dio.head<void>(source.url).timeout(const Duration(seconds: 5));
      } on DioException catch (error) {
        if (error.response?.statusCode != 405) rethrow;
        await dio.get<void>(source.url).timeout(const Duration(seconds: 5));
      }
      return stopwatch.elapsedMilliseconds;
    } finally {
      dio.close(force: true);
    }
  }

  Future<void> _pingAll() async {
    final platform = ref.read(platformInfoProvider);
    final allowedCatalog = mediaSourceCatalogForOs(platform.os);
    setState(() {
      _pinging = true;
      _latencies.clear();
    });
    await Future.wait(
      allowedCatalog.map((source) async {
        int? result;
        try {
          result = await _ping(source);
        } catch (_) {
          result = null;
        }
        if (mounted) setState(() => _latencies[source.id] = result);
      }),
    );
    if (mounted) setState(() => _pinging = false);
  }

  @override
  Widget build(BuildContext context) {
    final platform = ref.watch(platformInfoProvider);
    final preferences =
        ref.watch(mediaSourcePreferencesProvider).value ??
        MediaSourcePreferences.defaults();
    final controller = ref.read(mediaSourcePreferencesProvider.notifier);
    final allowedCatalog = mediaSourceCatalogForOs(platform.os);
    final catalog = {for (final s in allowedCatalog) s.id: s};
    final visibleIds = preferences.orderedSourceIds
        .where(catalog.containsKey)
        .toList(growable: false);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '片源管理与测速',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  TextButton(
                    key: const Key('ping_all_sources_button'),
                    onPressed: _pinging ? null : _pingAll,
                    child: const Text('一键测速'),
                  ),
                  TextButton(
                    key: const Key('reset_sources_button'),
                    onPressed: controller.resetToDefaults,
                    child: const Text('恢复默认'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ReorderableListView(
                buildDefaultDragHandles: false,
                onReorder: (oldIndex, newIndex) {
                  final fullOrder = preferences.orderedSourceIds;
                  final oldFull = fullOrder.indexOf(visibleIds[oldIndex]);
                  final newFull = newIndex >= visibleIds.length
                      ? fullOrder.length
                      : fullOrder.indexOf(visibleIds[newIndex]);
                  controller.reorder(oldFull, newFull);
                },
                children: [
                  for (var index = 0; index < visibleIds.length; index++)
                    if (catalog[visibleIds[index]] case final source?)
                      ListTile(
                        key: ValueKey('source_row_${source.id}'),
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: const Icon(Icons.drag_handle),
                        ),
                        title: Text(source.name),
                        subtitle: Text(
                          source.id == 'yinghua'
                              ? '${source.type} · CDN 可能返回 403，需手动启用'
                              : source.type,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_latencies.containsKey(source.id))
                              Text(
                                _latencies[source.id] == null
                                    ? '超时 / 不可达'
                                    : '${_latencies[source.id]} ms',
                                style: TextStyle(
                                  color:
                                      _latencies[source.id] == null ||
                                          _latencies[source.id]! > 1200
                                      ? Colors.red
                                      : _latencies[source.id]! < 400
                                      ? Colors.green
                                      : Colors.orange,
                                ),
                              ),
                            Switch(
                              key: Key('source_switch_${source.id}'),
                              value: !preferences.disabledSourceIds.contains(
                                source.id,
                              ),
                              onChanged: (value) =>
                                  controller.setSourceEnabled(source.id, value),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
