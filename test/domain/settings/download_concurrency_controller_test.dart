import 'package:animeko_flutter/domain/settings/download_concurrency_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('defaults to two and persists clamped changes', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final listener = container.listen(
      downloadConcurrencyControllerProvider,
      (_, _) {},
    );
    addTearDown(listener.close);
    expect(
      await container.read(downloadConcurrencyControllerProvider.future),
      2,
    );
    await container
        .read(downloadConcurrencyControllerProvider.notifier)
        .setMaxConcurrent(9);
    expect(container.read(downloadConcurrencyControllerProvider).value, 3);
    expect(
      (await SharedPreferences.getInstance()).getInt('download.max_concurrent'),
      3,
    );
    await container
        .read(downloadConcurrencyControllerProvider.notifier)
        .setMaxConcurrent(0);
    expect(container.read(downloadConcurrencyControllerProvider).value, 1);
  });
}
