// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'download_concurrency_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(DownloadConcurrencyController)
final downloadConcurrencyControllerProvider =
    DownloadConcurrencyControllerProvider._();

final class DownloadConcurrencyControllerProvider
    extends $AsyncNotifierProvider<DownloadConcurrencyController, int> {
  DownloadConcurrencyControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'downloadConcurrencyControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$downloadConcurrencyControllerHash();

  @$internal
  @override
  DownloadConcurrencyController create() => DownloadConcurrencyController();
}

String _$downloadConcurrencyControllerHash() =>
    r'4e8856e5ca27f245b5816f0fecf12a6b7f879396';

abstract class _$DownloadConcurrencyController extends $AsyncNotifier<int> {
  FutureOr<int> build();
  @$mustCallSuper
  @override
  void runBuild() {
    final ref = this.ref as $Ref<AsyncValue<int>, int>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<int>, int>,
              AsyncValue<int>,
              Object?,
              Object?
            >;
    element.handleCreate(ref, build);
  }
}
