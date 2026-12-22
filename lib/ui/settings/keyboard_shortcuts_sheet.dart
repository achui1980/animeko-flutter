// lib/ui/settings/keyboard_shortcuts_sheet.dart
import 'package:flutter/material.dart';

/// Descriptor for a single keyboard shortcut entry displayed in
/// [KeyboardShortcutsSheet].
class KeyboardShortcutItem {
  const KeyboardShortcutItem({
    required this.keys,
    required this.action,
    this.detail,
  });

  final List<String> keys;
  final String action;
  final String? detail;
}

/// Complete desktop player shortcut reference list.
const List<KeyboardShortcutItem> kPlayerKeyboardShortcuts = [
  KeyboardShortcutItem(keys: ['Space'], action: '播放 / 暂停'),
  KeyboardShortcutItem(
    keys: ['←', '→'],
    action: '快退 / 快进',
    detail: '单次步进 10 秒',
  ),
  KeyboardShortcutItem(keys: ['长按 →'], action: '3倍速播放', detail: '松开恢复原倍速'),
  KeyboardShortcutItem(keys: ['↑', '↓'], action: '调节音量', detail: '单次步进 5%'),
  KeyboardShortcutItem(keys: ['M'], action: '静音 / 取消静音'),
  KeyboardShortcutItem(keys: ['[', ']'], action: '上一集 / 下一集'),
  KeyboardShortcutItem(keys: ['S'], action: '跳过片头'),
  KeyboardShortcutItem(keys: ['F'], action: '切换全屏'),
  KeyboardShortcutItem(keys: ['P'], action: '切换小窗置顶'),
  KeyboardShortcutItem(keys: ['E'], action: '打开 / 关闭选集抽屉'),
  KeyboardShortcutItem(keys: ['Esc'], action: '退出全屏 / 关闭抽屉'),
];

/// Opens [KeyboardShortcutsSheet] as a modal bottom sheet.
Future<void> showKeyboardShortcutsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (sheetContext) => const KeyboardShortcutsSheet(),
  );
}

/// Modal sheet listing all desktop player keyboard shortcuts.
class KeyboardShortcutsSheet extends StatelessWidget {
  const KeyboardShortcutsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.keyboard_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('键盘快捷键一览', style: theme.textTheme.titleLarge),
                ),
                IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '桌面端播放器内可直接使用的键盘控制快捷键',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: kPlayerKeyboardShortcuts.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = kPlayerKeyboardShortcuts[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.action,
                                style: theme.textTheme.bodyLarge,
                              ),
                              if (item.detail != null)
                                Text(
                                  item.detail!,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (var i = 0; i < item.keys.length; i++) ...[
                              if (i > 0)
                                Text(
                                  '/',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              _KeycapBadge(label: item.keys[i]),
                            ],
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KeycapBadge extends StatelessWidget {
  const _KeycapBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          fontFamily: 'monospace',
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
