import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/subject/subject_models.dart';
import 'subject_cover.dart';

/// Horizontal scrollable strip of related subjects (prequels, sequels, movies,
/// spin-offs) shown on the subject detail screen when [relations] is non-empty.
class SubjectRelationsSection extends StatelessWidget {
  const SubjectRelationsSection({super.key, required this.relations});

  final List<SubjectRelation> relations;

  @override
  Widget build(BuildContext context) {
    if (relations.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('关联条目', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        SizedBox(
          height: 198,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: relations.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              return _RelationCard(relation: relations[index]);
            },
          ),
        ),
      ],
    );
  }
}

class _RelationCard extends StatelessWidget {
  const _RelationCard({required this.relation});

  static const double _cardWidth = 104;

  final SubjectRelation relation;

  void _navigate(BuildContext context) {
    final encodedName = Uri.encodeComponent(relation.displayName);
    final imageUrl = relation.imageUrl;
    final query = imageUrl == null || imageUrl.isEmpty
        ? 'name=$encodedName'
        : 'name=$encodedName&imageUrl=${Uri.encodeComponent(imageUrl)}';
    context.push('/subject/${relation.id}?$query');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SizedBox(
      width: _cardWidth,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _navigate(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                SubjectCover(imageUrl: relation.imageUrl, width: _cardWidth),
                if (relation.relation.isNotEmpty)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer.withValues(
                          alpha: 0.92,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        relation.relation,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              relation.displayName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
