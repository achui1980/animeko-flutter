import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'download_concurrency_controller.g.dart';

@riverpod
class DownloadConcurrencyController extends _$DownloadConcurrencyController {
  static const _key = 'download.max_concurrent';

  @override
  Future<int> build() async {
    ref.keepAlive();
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getInt(_key) ?? 2).clamp(1, 3);
  }

  Future<void> setMaxConcurrent(int value) async {
    final clamped = value.clamp(1, 3);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, clamped);
    state = AsyncData(clamped);
  }
}
