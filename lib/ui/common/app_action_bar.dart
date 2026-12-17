import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The shared "我的收藏" (collection) shortcut icon button used by
/// `AppBar.actions` on non-collection screens.
///
/// Hidden when already on `/collection` so icons never stack redundantly,
/// while preserving standalone `MaterialApp` widget-test compatibility.
List<Widget> buildStandardActions(BuildContext context) {
  final currentPath = GoRouter.maybeOf(context)?.state.uri.path;
  if (currentPath == '/collection') {
    return const [];
  }
  return [
    IconButton(
      icon: const Icon(Icons.bookmark),
      tooltip: '我的收藏',
      onPressed: () => context.go('/collection'),
    ),
  ];
}
