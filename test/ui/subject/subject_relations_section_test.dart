import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/ui/subject/subject_relations_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  group('SubjectRelationsSection', () {
    testWidgets('renders nothing when relations is empty', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SubjectRelationsSection(relations: [])),
        ),
      );

      expect(find.text('关联条目'), findsNothing);
    });

    testWidgets(
      'renders horizontal cards with relation badges, preferred Chinese title, '
      'and placeholder cover when imageUrl is null',
      (tester) async {
        const relations = [
          SubjectRelation(
            id: 1600,
            name: 'BLEACH',
            nameCn: '死神',
            relation: '前传',
          ),
          SubjectRelation(
            id: 412630,
            name: 'BLEACH 千年血戦篇-訣別譚-',
            nameCn: '',
            relation: '续集',
          ),
        ];

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: SubjectRelationsSection(relations: relations)),
          ),
        );

        expect(find.text('关联条目'), findsOneWidget);
        expect(find.text('前传'), findsOneWidget);
        expect(find.text('死神'), findsOneWidget);
        expect(find.text('续集'), findsOneWidget);
        expect(find.text('BLEACH 千年血戦篇-訣別譚-'), findsOneWidget);
        expect(
          find.byIcon(Icons.image_not_supported_outlined),
          findsNWidgets(2),
        );
      },
    );

    testWidgets('tapping a relation card navigates to /subject/:id', (
      tester,
    ) async {
      String? pushedUri;
      final router = GoRouter(
        initialLocation: '/current',
        routes: [
          GoRoute(
            path: '/current',
            builder: (context, state) => const Scaffold(
              body: SubjectRelationsSection(
                relations: [
                  SubjectRelation(
                    id: 412630,
                    name: 'BLEACH 千年血戦篇-訣別譚-',
                    nameCn: '境·界 千年血战篇-诀别谭-',
                    relation: '续集',
                    imageUrl: 'https://lain.bgm.tv/pic/cover/c/412630.jpg',
                  ),
                ],
              ),
            ),
          ),
          GoRoute(
            path: '/subject/:subjectId',
            builder: (context, state) {
              pushedUri = state.uri.toString();
              return Scaffold(
                body: Text('Subject ${state.pathParameters['subjectId']}'),
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump();

      await tester.tap(find.text('境·界 千年血战篇-诀别谭-'));
      await tester.pumpAndSettle();

      expect(find.text('Subject 412630'), findsOneWidget);
      expect(pushedUri, contains('/subject/412630'));
      expect(pushedUri, contains(Uri.encodeComponent('境·界 千年血战篇-诀别谭-')));
    });
  });
}
