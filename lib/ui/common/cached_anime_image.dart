import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/cache/image_disk_cache.dart';

/// Displays an anime cover/banner image backed by [ImageDiskCache] and decoded
/// at a bounded thumbnail [cacheWidth] to avoid decoding full-resolution
/// posters into GPU memory.
///
/// In widget tests (when [WidgetsBinding.instance] is a
/// `TestWidgetsFlutterBinding` and no explicit [cache] is injected), this
/// widget falls back directly to [Image.network] so standalone widget tests
/// without [ProviderScope] or `path_provider` plugins run synchronously and
/// cleanly.
class CachedAnimeImage extends StatefulWidget {
  const CachedAnimeImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.maxCacheWidth = 480,
    this.fit = BoxFit.cover,
    this.errorBuilder,
    this.cache,
  });

  final String imageUrl;
  final double? width;
  final double? height;
  final int maxCacheWidth;
  final BoxFit fit;
  final ImageErrorWidgetBuilder? errorBuilder;
  final ImageDiskCache? cache;

  /// Computes a bounded pixel decode width from logical [width] and
  /// [devicePixelRatio], capped at [maxCacheWidth].
  static int resolveCacheWidth({
    required double devicePixelRatio,
    double? width,
    int maxCacheWidth = 480,
  }) {
    final safeMax = maxCacheWidth < 1 ? 1 : maxCacheWidth;
    final dpr = (devicePixelRatio.isFinite && devicePixelRatio > 0)
        ? devicePixelRatio
        : 1.0;
    if (width != null && width.isFinite && width > 0) {
      final scaled = (width * dpr).round();
      return scaled.clamp(1, safeMax);
    }
    return safeMax;
  }

  static bool _isWidgetTestBinding() {
    final typeName = WidgetsBinding.instance.runtimeType.toString();
    return typeName.contains('TestWidgetsFlutterBinding');
  }

  @override
  State<CachedAnimeImage> createState() => _CachedAnimeImageState();
}

class _CachedAnimeImageState extends State<CachedAnimeImage> {
  static final ImageDiskCache _sharedFallbackCache = ImageDiskCache();

  Future<Uint8List?>? _bytesFuture;
  String? _loadedUrl;
  ImageDiskCache? _resolvedCache;

  bool get _bypassDiskCache =>
      widget.cache == null && CachedAnimeImage._isWidgetTestBinding();

  ImageDiskCache _lookupCache(BuildContext context) {
    if (widget.cache != null) return widget.cache!;
    try {
      return ProviderScope.containerOf(
        context,
        listen: false,
      ).read(imageDiskCacheProvider);
    } catch (_) {
      return _sharedFallbackCache;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFetchIfNeeded();
  }

  @override
  void didUpdateWidget(covariant CachedAnimeImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.cache != widget.cache) {
      _syncFetchIfNeeded(force: true);
    }
  }

  void _syncFetchIfNeeded({bool force = false}) {
    if (_bypassDiskCache) {
      _bytesFuture = null;
      _loadedUrl = null;
      _resolvedCache = null;
      return;
    }
    final trimmed = widget.imageUrl.trim();
    if (trimmed.isEmpty) {
      _bytesFuture = null;
      _loadedUrl = trimmed;
      return;
    }
    final cache = _lookupCache(context);
    if (!force && _loadedUrl == trimmed && identical(_resolvedCache, cache)) {
      return;
    }
    _loadedUrl = trimmed;
    _resolvedCache = cache;
    _bytesFuture = cache.getOrFetch(trimmed);
  }

  Widget _defaultPlaceholder(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: widget.width,
      height: widget.height,
      color: colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: const Icon(Icons.image_not_supported_outlined),
    );
  }

  Widget _buildErrorWidget(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
  ) {
    final builder = widget.errorBuilder;
    if (builder != null) {
      return builder(context, error, stackTrace);
    }
    return _defaultPlaceholder(context);
  }

  Widget _buildNetworkFallback(BuildContext context, int cacheWidth) {
    return Image.network(
      widget.imageUrl,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      cacheWidth: cacheWidth,
      errorBuilder: _buildErrorWidget,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final cacheWidth = CachedAnimeImage.resolveCacheWidth(
      devicePixelRatio: dpr,
      width: widget.width,
      maxCacheWidth: widget.maxCacheWidth,
    );

    if (_bypassDiskCache) {
      return _buildNetworkFallback(context, cacheWidth);
    }

    if (widget.imageUrl.trim().isEmpty) {
      return _buildErrorWidget(context, ArgumentError('Empty imageUrl'), null);
    }

    final future = _bytesFuture;
    if (future == null) {
      return _buildNetworkFallback(context, cacheWidth);
    }

    return FutureBuilder<Uint8List?>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Container(
            width: widget.width,
            height: widget.height,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
          );
        }
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            width: widget.width,
            height: widget.height,
            fit: widget.fit,
            cacheWidth: cacheWidth,
            gaplessPlayback: true,
            errorBuilder: _buildErrorWidget,
          );
        }
        return _buildNetworkFallback(context, cacheWidth);
      },
    );
  }
}
