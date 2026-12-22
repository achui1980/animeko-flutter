// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'anime4k_shader_manager.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(anime4kShaderManager)
final anime4kShaderManagerProvider = Anime4kShaderManagerProvider._();

final class Anime4kShaderManagerProvider
    extends
        $FunctionalProvider<
          Anime4kShaderManager,
          Anime4kShaderManager,
          Anime4kShaderManager
        >
    with $Provider<Anime4kShaderManager> {
  Anime4kShaderManagerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'anime4kShaderManagerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$anime4kShaderManagerHash();

  @$internal
  @override
  $ProviderElement<Anime4kShaderManager> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Anime4kShaderManager create(Ref ref) {
    return anime4kShaderManager(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Anime4kShaderManager value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Anime4kShaderManager>(value),
    );
  }
}

String _$anime4kShaderManagerHash() =>
    r'4565896cca007d08c946d88475c56966a356819a';
