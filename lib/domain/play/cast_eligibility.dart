import '../../data/agedm/agedm_models.dart';
import '../../data/anime1/anime1_models.dart';
import '../../data/dilidili/dilidili_models.dart';
import '../../data/omofun/omofun_models.dart';
import '../../data/torrent/torrent_playback_source.dart';
import '../../data/xifan/xifan_models.dart';
import '../../data/yinghua/yinghua_models.dart';
import '../download/local_file_playback_source.dart';
import '../media/media_source.dart';

/// Returns true when [source]'s raw URL can be fetched directly by a remote TV
/// (AirPlay or DLNA MediaRenderer) without routing through [LanCastProxyServer].
bool isDirectCastable(MediaPlaybackSource source) {
  switch (source) {
    case LocalFilePlaybackSource():
    case TorrentPlaybackSource():
    case Anime1PlaybackSource():
      return false;
    case XifanPlaybackSource(:final url):
    case AgedmPlaybackSource(:final url):
    case OmofunPlaybackSource(:final url):
    case YinghuaPlaybackSource(:final url):
    case DilidiliPlaybackSource(:final url):
      return _isNonLoopbackNetworkUrl(url);
  }
  return false;
}

/// Returns true when [source] can be exposed to a LAN TV via
/// [LanCastProxyServer] (local files, cookie-gated streams, BT loopback HTTP).
bool isLanProxyCastable(MediaPlaybackSource source) {
  switch (source) {
    case LocalFilePlaybackSource():
    case TorrentPlaybackSource():
      return true;
    case Anime1PlaybackSource(:final url):
      return _isHttpOrHttps(url);
    case XifanPlaybackSource(:final url):
    case AgedmPlaybackSource(:final url):
    case OmofunPlaybackSource(:final url):
    case YinghuaPlaybackSource(:final url):
    case DilidiliPlaybackSource(:final url):
      return _isHttpOrHttps(url) && !_isNonLoopbackNetworkUrl(url);
  }
  return false;
}

/// Returns true when [source] can be cast on the current device (via AirPlay or
/// DLNA), either directly or through [LanCastProxyServer].
bool isCastable(MediaPlaybackSource source, {bool lanProxyAvailable = true}) {
  if (isDirectCastable(source)) return true;
  return lanProxyAvailable && isLanProxyCastable(source);
}

/// Picks the best cast-compatible candidate from [candidates], preferring a
/// direct network CDN stream before falling back to a LAN-proxied source.
MediaPlaybackSource? selectCastableSource(
  List<MediaPlaybackSource> candidates, {
  int preferredIndex = 0,
  bool lanProxyAvailable = true,
}) {
  if (candidates.isEmpty) return null;
  if (preferredIndex >= 0 && preferredIndex < candidates.length) {
    final preferred = candidates[preferredIndex];
    if (isDirectCastable(preferred)) return preferred;
  }
  for (final candidate in candidates) {
    if (isDirectCastable(candidate)) return candidate;
  }
  if (!lanProxyAvailable) return null;
  if (preferredIndex >= 0 && preferredIndex < candidates.length) {
    final preferred = candidates[preferredIndex];
    if (isLanProxyCastable(preferred)) return preferred;
  }
  for (final candidate in candidates) {
    if (isLanProxyCastable(candidate)) return candidate;
  }
  return null;
}

bool _isHttpOrHttps(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
  final scheme = uri.scheme.toLowerCase();
  return scheme == 'http' || scheme == 'https';
}

bool _isNonLoopbackNetworkUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return false;
  final host = uri.host.toLowerCase();
  if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
    return false;
  }
  return true;
}
