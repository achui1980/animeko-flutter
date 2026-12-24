import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'media_source_preferences_storage.g.dart';

class MediaSourceDescriptor {
  const MediaSourceDescriptor(
    this.id,
    this.name,
    this.type,
    this.url, {
    this.defaultEnabled = true,
  });
  final String id;
  final String name;
  final String type;
  final String url;
  final bool defaultEnabled;
}

const mediaSourceCatalog = <MediaSourceDescriptor>[
  MediaSourceDescriptor('anime1', 'Anime1', '直连', 'https://anime1.me'),
  MediaSourceDescriptor('xifan', '稀饭动漫', '直连', 'https://dm1.xfdm.pro'),
  MediaSourceDescriptor('agedm', 'AGE动漫', '直连', 'https://api.agedm.io/v2'),
  MediaSourceDescriptor('omofun', 'OmoFun', '直连', 'https://omofun.in'),
  MediaSourceDescriptor('dilidili', '嘀哩嘀哩', '直连', 'https://dilidili.io'),
  MediaSourceDescriptor('mikan', '蜜柑计划 (BT)', 'BT', 'https://mikanani.me'),
  MediaSourceDescriptor(
    'yinghua',
    '樱花动漫 (实验性)',
    '实验性',
    'https://www.yinghua2.com',
    defaultEnabled: false,
  ),
];

/// Returns true on desktop platforms where the external `rqbit` sidecar binary
/// can be spawned (`Process.start`).
bool supportsDesktopTorrentSidecar(String os) =>
    os == 'macos' || os == 'windows' || os == 'linux';

/// Filters [mediaSourceCatalog] to sources supported on [os].
List<MediaSourceDescriptor> mediaSourceCatalogForOs(String os) {
  if (supportsDesktopTorrentSidecar(os)) return mediaSourceCatalog;
  return mediaSourceCatalog
      .where((descriptor) => descriptor.id != 'mikan')
      .toList(growable: false);
}

class MediaSourcePreferences {
  MediaSourcePreferences({
    required List<String> orderedSourceIds,
    required Set<String> disabledSourceIds,
  }) : orderedSourceIds = List.unmodifiable(orderedSourceIds),
       disabledSourceIds = Set.unmodifiable(disabledSourceIds);
  final List<String> orderedSourceIds;
  final Set<String> disabledSourceIds;

  bool isEnabled(String id) => !disabledSourceIds.contains(id);

  factory MediaSourcePreferences.defaults() => MediaSourcePreferences(
    orderedSourceIds: mediaSourceCatalog.map((s) => s.id).toList(),
    disabledSourceIds: mediaSourceCatalog
        .where((s) => !s.defaultEnabled)
        .map((s) => s.id)
        .toSet(),
  );
}

class MediaSourcePreferencesStorage {
  MediaSourcePreferencesStorage(this._prefs);
  final SharedPreferences _prefs;
  static const _orderKey = 'media_sources.order';
  static const _disabledKey = 'media_sources.disabled';

  MediaSourcePreferences load() {
    final storedOrder = _prefs.getStringList(_orderKey);
    final ids = mediaSourceCatalog.map((s) => s.id).toSet();
    final order = <String>[];
    for (final id in storedOrder ?? <String>[]) {
      if (ids.contains(id) && !order.contains(id)) order.add(id);
    }
    final disabled = (_prefs.getStringList(_disabledKey) ?? <String>[])
        .where(ids.contains)
        .toSet();
    for (final source in mediaSourceCatalog) {
      if (!order.contains(source.id)) {
        order.add(source.id);
        if (!source.defaultEnabled) disabled.add(source.id);
      }
    }
    return MediaSourcePreferences(
      orderedSourceIds: order,
      disabledSourceIds: disabled,
    );
  }

  Future<void> save(MediaSourcePreferences value) async {
    await _prefs.setStringList(_orderKey, value.orderedSourceIds);
    await _prefs.setStringList(_disabledKey, value.disabledSourceIds.toList());
  }
}

@riverpod
Future<MediaSourcePreferencesStorage> mediaSourcePreferencesStorage(
  Ref ref,
) async => MediaSourcePreferencesStorage(await SharedPreferences.getInstance());

@riverpod
class MediaSourcePreferencesController
    extends _$MediaSourcePreferencesController {
  Future<void> _pending = Future.value();

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next.then((_) {}, onError: (Object error, StackTrace stack) {});
    return next;
  }

  @override
  Future<MediaSourcePreferences> build() async =>
      (await ref.watch(mediaSourcePreferencesStorageProvider.future)).load();

  Future<void> setSourceEnabled(String sourceId, bool enabled) =>
      _enqueue(() async {
        final current = await future;
        if (!current.orderedSourceIds.contains(sourceId)) return;
        final disabled = {...current.disabledSourceIds};
        if (enabled) {
          disabled.remove(sourceId);
        } else {
          disabled.add(sourceId);
        }
        await _save(
          MediaSourcePreferences(
            orderedSourceIds: current.orderedSourceIds,
            disabledSourceIds: disabled,
          ),
        );
      });

  /// [newIndex] follows ReorderableListView's original onReorder contract.
  Future<void> reorder(int oldIndex, int newIndex) => _enqueue(() async {
    final current = await future;
    final order = [...current.orderedSourceIds];
    if (oldIndex < 0 ||
        oldIndex >= order.length ||
        newIndex < 0 ||
        newIndex > order.length) {
      return;
    }
    if (newIndex > oldIndex) newIndex--;
    order.insert(newIndex, order.removeAt(oldIndex));
    await _save(
      MediaSourcePreferences(
        orderedSourceIds: order,
        disabledSourceIds: current.disabledSourceIds,
      ),
    );
  });

  Future<void> resetToDefaults() =>
      _enqueue(() => _save(MediaSourcePreferences.defaults()));

  Future<void> _save(MediaSourcePreferences value) async {
    state = AsyncData(value);
    await (await ref.read(
      mediaSourcePreferencesStorageProvider.future,
    )).save(value);
  }
}

// Short public name for the controller provider.
final mediaSourcePreferencesProvider = mediaSourcePreferencesControllerProvider;
