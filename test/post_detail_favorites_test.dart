import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_e621_viewer/features/favorites/providers/favorites_provider.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';
import 'package:flutter_e621_viewer/features/posts/views/post_detail_screen.dart';
import 'package:flutter_e621_viewer/features/settings/providers/settings_provider.dart';

E621Post _post(int id) => E621Post(
  id: id,
  createdAt: '2026-01-01',
  file: const PostFile(
    width: 100,
    height: 100,
    ext: 'jpg',
    size: 3,
    md5: 'test',
  ),
  preview: const PostPreview(width: 100, height: 100),
  score: const PostScore(up: 0, down: 0, total: 0),
  tags: PostTags(general: ['post_$id']),
  rating: 's',
  favCount: 0,
  flags: const PostFlags(pending: false, flagged: false, deleted: false),
);

Future<ProviderContainer> _container() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pumpDetail(
  WidgetTester tester,
  ProviderContainer container,
  PostDetailArgs args,
) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: PostDetailScreen(args: args)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('favorite icon follows favorite state immediately', (
    tester,
  ) async {
    final container = await _container();
    container.read(favoritesProvider.notifier).add(_post(1));
    await _pumpDetail(
      tester,
      container,
      const PostDetailArgs(index: 0, source: PostDetailSource.favorites),
    );

    expect(find.widgetWithIcon(IconButton, Icons.favorite), findsOneWidget);
    expect(
      find.widgetWithIcon(IconButton, Icons.favorite_border),
      findsNothing,
    );

    await tester.tap(find.widgetWithIcon(IconButton, Icons.favorite));
    await tester.pump();
    expect(
      find.widgetWithIcon(IconButton, Icons.favorite_border),
      findsOneWidget,
    );
    expect(container.read(favoritesProvider), isEmpty);
    expect(find.byIcon(Icons.broken_image), findsNothing);

    await tester.tap(find.widgetWithIcon(IconButton, Icons.favorite_border));
    await tester.pump();
    expect(find.widgetWithIcon(IconButton, Icons.favorite), findsOneWidget);
    expect(container.read(favoritesProvider).single.id, 1);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'unfavoriting the last page keeps the same post visible and reversible',
    (tester) async {
      final container = await _container();
      final favorites = container.read(favoritesProvider.notifier);
      favorites.add(_post(1));
      favorites.add(_post(2));
      expect(container.read(favoritesProvider).map((p) => p.id), [2, 1]);

      await _pumpDetail(
        tester,
        container,
        const PostDetailArgs(index: 1, source: PostDetailSource.favorites),
      );
      expect(find.text('#1'), findsOneWidget);

      await tester.tap(find.widgetWithIcon(IconButton, Icons.favorite));
      await tester.pump();
      expect(container.read(favoritesProvider).map((p) => p.id), [2]);
      expect(find.text('#1'), findsOneWidget);
      expect(find.byIcon(Icons.broken_image), findsNothing);
      expect(
        find.widgetWithIcon(IconButton, Icons.favorite_border),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithIcon(IconButton, Icons.favorite_border));
      await tester.pump();
      expect(container.read(favoritesProvider).map((p) => p.id), [1, 2]);
      expect(find.text('#1'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    },
  );
}
