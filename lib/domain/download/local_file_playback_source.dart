import '../media/media_source.dart';

class LocalDownloadedEpisode implements MediaEpisode {
  const LocalDownloadedEpisode({
    required this.sourceId,
    required this.title,
    required this.localPath,
  });

  @override
  final String sourceId;

  @override
  final String title;

  final String localPath;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocalDownloadedEpisode &&
          other.sourceId == sourceId &&
          other.title == title &&
          other.localPath == localPath;

  @override
  int get hashCode => Object.hash(sourceId, title, localPath);
}

class LocalFilePlaybackSource extends MediaPlaybackSource {
  const LocalFilePlaybackSource(this.localPath);
  final String localPath;
  @override
  String get url => localPath;
  @override
  Map<String, String> get headers => const {};
  @override
  String get label => '本地下载';
}
