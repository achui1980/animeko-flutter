// lib/ui/player/cast_device_sheet.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/play/dlna_discovery_service.dart';
import '../../data/play/dlna_models.dart';
import '../../domain/play/cast_controller.dart';
import '../../domain/play/cast_state.dart';
import '../../platform/platform_info.dart';
import 'airplay_button.dart';

/// Unified device-picker sheet for cross-platform casting.
///
/// On macOS, displays both the native system AirPlay route-picker card and
/// discovered LAN UPnP/DLNA MediaRenderers. On Windows, Android, iOS, and
/// Linux, displays the LAN DLNA MediaRenderer list directly.
class CastDeviceSheet extends ConsumerStatefulWidget {
  const CastDeviceSheet({
    super.key,
    required this.onSelectDlnaDevice,
    this.onDisconnect,
  });

  final ValueChanged<DlnaDevice> onSelectDlnaDevice;
  final VoidCallback? onDisconnect;

  @override
  ConsumerState<CastDeviceSheet> createState() => _CastDeviceSheetState();
}

class _CastDeviceSheetState extends ConsumerState<CastDeviceSheet> {
  StreamSubscription<List<DlnaDevice>>? _discoverySubscription;
  List<DlnaDevice> _devices = const [];
  bool _isScanning = false;

  @override
  void initState() {
    super.initState();
    _startDiscovery(fromInit: true);
  }

  @override
  void dispose() {
    unawaited(_discoverySubscription?.cancel());
    _discoverySubscription = null;
    super.dispose();
  }

  void _startDiscovery({bool fromInit = false}) {
    unawaited(_discoverySubscription?.cancel());
    if (fromInit) {
      _devices = const [];
      _isScanning = true;
    } else {
      setState(() {
        _devices = const [];
        _isScanning = true;
      });
    }
    _discoverySubscription = ref
        .read(dlnaDiscoveryServiceProvider)
        .discover()
        .listen(
          (devices) {
            if (!mounted) return;
            setState(() {
              _devices = devices;
            });
          },
          onError: (_) {
            if (!mounted) return;
            setState(() {
              _isScanning = false;
            });
          },
          onDone: () {
            if (!mounted) return;
            setState(() {
              _isScanning = false;
            });
          },
        );
  }

  static String? _deviceSubtitle(DlnaDevice device) {
    final model = device.modelName?.trim();
    final host = Uri.tryParse(device.locationUrl)?.host;
    if (model != null && model.isNotEmpty && host != null && host.isNotEmpty) {
      return '$model · $host';
    }
    if (model != null && model.isNotEmpty) return model;
    if (host != null && host.isNotEmpty) return host;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CastState>(castControllerProvider, (previous, next) {
      final wasAirPlayCasting =
          previous?.status == CastStatus.casting &&
          previous?.backend == CastBackend.airPlay;
      final isNowAirPlayCasting =
          next.status == CastStatus.casting &&
          next.backend == CastBackend.airPlay;
      if (!wasAirPlayCasting && isNowAirPlayCasting) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      }
    });

    final platform = ref.watch(platformInfoProvider);
    final showAirPlay = platform.os == 'macos';
    final castState = ref.watch(castControllerProvider);
    final isCasting = castState.status == CastStatus.casting;
    final activeDlnaDevice = castState.backend == CastBackend.dlna
        ? ref.read(castControllerProvider.notifier).activeDlnaDevice
        : null;

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final trimmedActiveName = castState.deviceName?.trim();
    final activeDeviceLabel =
        (trimmedActiveName != null && trimmedActiveName.isNotEmpty)
        ? trimmedActiveName
        : '外部设备';

    return SafeArea(
      key: const Key('cast-device-sheet'),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.cast_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '选择投屏设备',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '关闭',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      if (Navigator.of(context).canPop()) {
                        Navigator.of(context).pop();
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isCasting) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer.withValues(
                              alpha: 0.45,
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: colorScheme.primary.withValues(
                                alpha: 0.35,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.cast_connected_rounded,
                                size: 20,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '当前正在投屏到 $activeDeviceLabel',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonalIcon(
                                key: const Key('sheet-cast-disconnect-button'),
                                onPressed:
                                    widget.onDisconnect ??
                                    () => unawaited(
                                      ref
                                          .read(castControllerProvider.notifier)
                                          .stop(),
                                    ),
                                icon: const Icon(
                                  Icons.link_off_rounded,
                                  size: 16,
                                ),
                                label: const Text('结束投屏'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (showAirPlay) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E222B),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.airplay_rounded,
                                size: 20,
                                color: Colors.white70,
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  '系统隔空播放 (AirPlay)',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              AirPlayButton(
                                visible: true,
                                deferUntilRouteSettled: true,
                                isCasting:
                                    isCasting &&
                                    castState.backend == CastBackend.airPlay,
                                deviceName: castState.deviceName,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '局域网电视 / 盒子 (DLNA)',
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (_isScanning) ...[
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 6),
                          ],
                          TextButton.icon(
                            key: const Key('cast-rescan-button'),
                            onPressed: _startDiscovery,
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('重新扫描'),
                          ),
                        ],
                      ),
                      if (_devices.isNotEmpty)
                        for (final device in _devices)
                          Builder(
                            builder: (context) {
                              final subtitleText = _deviceSubtitle(device);
                              final isActiveDlna =
                                  isCasting &&
                                  castState.backend == CastBackend.dlna &&
                                  (activeDlnaDevice == device ||
                                      castState.deviceName ==
                                          device.friendlyName);
                              return ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                leading: Icon(
                                  Icons.tv_rounded,
                                  color: isActiveDlna
                                      ? colorScheme.primary
                                      : null,
                                ),
                                title: Text(device.friendlyName),
                                subtitle: subtitleText != null
                                    ? Text(subtitleText)
                                    : null,
                                selected: isActiveDlna,
                                trailing: Icon(
                                  isActiveDlna
                                      ? Icons.check_rounded
                                      : Icons.chevron_right_rounded,
                                ),
                                onTap: () => widget.onSelectDlnaDevice(device),
                              );
                            },
                          )
                      else if (_isScanning)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 16,
                          ),
                          child: Text(
                            '正在搜索同一 Wi-Fi 下的电视与投屏盒子…',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 16,
                          ),
                          child: Text(
                            '未发现局域网投屏设备，请确认电视/盒子与当前设备处于同一 Wi-Fi 并已开启 DLNA 投屏',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
