import 'dart:io' show Platform;

import '../../data/agedm/agedm_models.dart';
import '../../data/anime1/anime1_models.dart';
import '../../data/dilidili/dilidili_models.dart';
import '../../data/omofun/omofun_models.dart';
import '../../data/torrent/torrent_playback_source.dart';
import '../../data/xifan/xifan_models.dart';
import '../../data/yinghua/yinghua_models.dart';
import '../download/local_file_playback_source.dart';
import '../media/media_source.dart';

bool _isKnownHttpSource(MediaPlaybackSource source) =>
    source is XifanPlaybackSource ||
    source is AgedmPlaybackSource ||
    source is OmofunPlaybackSource ||
    source is YinghuaPlaybackSource ||
    source is DilidiliPlaybackSource;

bool _isLoopbackOrLocalUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return true;
  if (uri.scheme == 'file') return true;
  final host = uri.host.toLowerCase();
  return host == '127.0.0.1' || host == 'localhost' || host == '::1';
}

bool isDirectCastable(MediaPlaybackSource source) =>
    _isKnownHttpSource(source) && !_isLoopbackOrLocalUrl(source.url);

bool isLanProxyCastable(MediaPlaybackSource source) =>
    source is LocalFilePlaybackSource ||
    source is Anime1PlaybackSource ||
    source is TorrentPlaybackSource ||
    (_isKnownHttpSource(source) && _isLoopbackOrLocalUrl(source.url));

bool isCastable(
  MediaPlaybackSource source, {
  bool Function() isMacOS = _realIsMacOS,
  bool lanProxyAvailable = true,
}) =>
    isMacOS() &&
    (isDirectCastable(source) ||
        (lanProxyAvailable && isLanProxyCastable(source)));

MediaPlaybackSource? selectCastableSource(
  List<MediaPlaybackSource> candidates, {
  int preferredIndex = 0,
  bool Function() isMacOS = _realIsMacOS,
  bool lanProxyAvailable = true,
}) {
  if (!isMacOS()) return null;
  final preferred = preferredIndex >= 0 && preferredIndex < candidates.length
      ? candidates[preferredIndex]
      : null;
  if (preferred != null && isDirectCastable(preferred)) return preferred;
  for (final source in candidates) {
    if (isDirectCastable(source)) return source;
  }
  if (!lanProxyAvailable) return null;
  if (preferred != null && isLanProxyCastable(preferred)) return preferred;
  for (final source in candidates) {
    if (isLanProxyCastable(source)) return source;
  }
  return null;
}

bool _realIsMacOS() => Platform.isMacOS;
