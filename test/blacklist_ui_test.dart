import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_e621_viewer/core/constants/pref_keys.dart';
import 'package:flutter_e621_viewer/core/constants/strings.dart';
import 'package:flutter_e621_viewer/core/widgets/blocked_post_placeholder.dart';
import 'package:flutter_e621_viewer/core/widgets/native_web_image.dart';
import 'package:flutter_e621_viewer/core/widgets/media_player.dart';
import 'package:flutter_e621_viewer/features/favorites/providers/favorites_provider.dart';
import 'package:flutter_e621_viewer/features/favorites/views/favorites_screen.dart';
import 'package:flutter_e621_viewer/features/history/providers/history_provider.dart';
import 'package:flutter_e621_viewer/features/history/views/history_screen.dart';
import 'package:flutter_e621_viewer/features/home/views/home_screen.dart';
import 'package:flutter_e621_viewer/features/home/widgets/post_card.dart';
import 'package:flutter_e621_viewer/features/popular/providers/popular_provider.dart';
import 'package:flutter_e621_viewer/features/popular/views/popular_screen.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';
import 'package:flutter_e621_viewer/features/posts/providers/post_list_provider.dart';
import 'package:flutter_e621_viewer/features/posts/views/post_detail_screen.dart';
import 'package:flutter_e621_viewer/features/posts/widgets/tag_group_section.dart';
import 'package:flutter_e621_viewer/features/settings/providers/settings_provider.dart';
import 'package:flutter_e621_viewer/features/settings/views/blacklist_screen.dart';

final _post = E621Post(
  id: 42,
  createdAt: '2026-01-01',
  file: const PostFile(
    width: 100,
    height: 100,
    ext: 'webm',
    size: 1000,
    md5: 'test',
    url: 'https://example.invalid/video.webm',
  ),
  preview: const PostPreview(
    width: 100,
    height: 100,
    url: 'https://example.invalid/preview.jpg',
  ),
  score: const PostScore(up: 10, down: 0, total: 10),
  tags: const PostTags(general: ['blocked_tag']),
  rating: 's',
  favCount: 5,
  flags: const PostFlags(pending: false, flagged: false, deleted: false),
);

class _PostList extends PostListNotifier {
  @override
  PostListState build() => PostListState(posts: [_post]);

  @override
  Future<void> loadPosts({bool isRefresh = false, int? targetPage}) async {}
}

class _GalleryPostList extends _PostList {
  @override
  PostListState build() => PostListState(
    posts: [
      _post.copyWith(file: _post.file.copyWith(ext: 'jpg')),
      _post.copyWith(
        id: 43,
        file: _post.file.copyWith(url: null),
        tags: const PostTags(general: ['other_tag']),
      ),
    ],
  );
}

void main() {
  Future<ProviderContainer> container({
    List<String> rules = const ['blocked_tag'],
    PostListNotifier Function() postList = _PostList.new,
  }) async {
    SharedPreferences.setMockInitialValues({PrefKeys.blacklistedTags: rules});
    final prefs = await SharedPreferences.getInstance();
    final result = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        postListProvider.overrideWith(postList),
        for (final scale in PopularScale.values)
          popularPostsProvider(scale).overrideWith((ref) async => [_post]),
      ],
    );
    addTearDown(result.dispose);
    result.read(favoritesProvider.notifier).add(_post);
    result.read(historyProvider.notifier).record(_post);
    return result;
  }

  Future<void> pump(
    WidgetTester tester,
    ProviderContainer state,
    Widget screen,
  ) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: state,
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final screen in <String, Widget>{
    'browse': const HomeScreen(),
    'popular': const PopularScreen(),
    'favorites': const FavoritesScreen(),
    'history': const HistoryScreen(),
  }.entries) {
    testWidgets('${screen.key} keeps a blocked slot without building media', (
      tester,
    ) async {
      final state = await container();
      await pump(tester, state, screen.value);
      expect(find.byType(BlockedPostPlaceholder), findsAtLeastNWidgets(1));
      expect(find.byType(NativeWebImage), findsNothing);
      expect(find.byType(MediaPlayer), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final source in PostDetailSource.values) {
    testWidgets(
      'direct ${source.name} detail route cannot reveal blocked media or actions',
      (tester) async {
        final state = await container();
        if (source == PostDetailSource.popular) {
          await state.read(popularPostsProvider(PopularScale.day).future);
        }
        await pump(
          tester,
          state,
          PostDetailScreen(
            args: PostDetailArgs(
              index: 0,
              source: source,
              scale: PopularScale.day,
            ),
          ),
        );
        expect(find.byType(BlockedPostPlaceholder), findsOneWidget);
        expect(find.byType(NativeWebImage), findsNothing);
        expect(find.byType(MediaPlayer), findsNothing);
        expect(find.byIcon(Icons.download), findsNothing);
        expect(find.byIcon(Icons.favorite_border), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('blacklist toggle updates an existing card immediately', (
    tester,
  ) async {
    final state = await container();
    final noNetworkPost = _post.copyWith(
      file: _post.file.copyWith(url: null),
      preview: _post.preview.copyWith(url: null),
    );
    await pump(
      tester,
      state,
      Scaffold(
        body: SizedBox(
          width: 150,
          height: 150,
          child: PostCard(post: noNetworkPost),
        ),
      ),
    );
    expect(find.byType(BlockedPostPlaceholder), findsOneWidget);
    state.read(settingsProvider.notifier).updateEnableBlacklist(false);
    await tester.pumpAndSettle();
    expect(find.byType(BlockedPostPlaceholder), findsNothing);
    state.read(settingsProvider.notifier).updateEnableBlacklist(true);
    await tester.pumpAndSettle();
    expect(find.byType(BlockedPostPlaceholder), findsOneWidget);
  });

  testWidgets('a literal colon tag can be blacklisted from the tag menu', (
    tester,
  ) async {
    final state = await container(rules: []);
    await pump(
      tester,
      state,
      const Scaffold(
        body: TagGroupSection(tags: PostTags(general: ['16:9'])),
      ),
    );
    await tester.longPress(find.text('16:9'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(Strings.addToBlacklist));
    await tester.pumpAndSettle();
    expect(state.read(settingsProvider).blacklistedTags, ['16:9']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'blacklisting a zoomed post releases paging, even after unblocking',
    (tester) async {
      final state = await container(rules: [], postList: _GalleryPostList.new);
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: state,
          child: const MaterialApp(
            home: PostDetailScreen(args: PostDetailArgs(index: 0)),
          ),
        ),
      );
      await tester.pump();
      final viewer = tester.widget<InteractiveViewer>(
        find.byType(InteractiveViewer),
      );
      viewer.transformationController!.value = Matrix4.identity()
        ..scaleByDouble(2, 2, 1, 1);
      await tester.pump();
      expect(
        tester
            .widget<PageView>(find.byType(PageView))
            .physics!
            .allowUserScrolling,
        isFalse,
      );

      state.read(settingsProvider.notifier).addBlacklistTag('blocked_tag');
      await tester.pump();
      expect(find.byType(BlockedPostPlaceholder), findsOneWidget);
      expect(
        tester
                .widget<PageView>(find.byType(PageView))
                .physics
                ?.allowUserScrolling ??
            true,
        isTrue,
      );
      state.read(settingsProvider.notifier).removeBlacklistTag('blocked_tag');
      await tester.pump();
      expect(
        tester
                .widget<PageView>(find.byType(PageView))
                .physics
                ?.allowUserScrolling ??
            true,
        isTrue,
      );
      state.read(settingsProvider.notifier).addBlacklistTag('blocked_tag');
      await tester.pump();
      await tester.drag(find.byType(PageView), const Offset(-1000, 0));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('#43'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'legacy unknown rule is reported in settings without disabling valid rules',
    (tester) async {
      final state = await container(rules: ['blocked_tag', 'pool:1']);
      await pump(
        tester,
        state,
        const PostDetailScreen(args: PostDetailArgs(index: 0)),
      );
      expect(find.text('黑名单规则需要修正'), findsOneWidget);
      expect(find.text('另有无法识别的旧规则未生效，可在设置中修正'), findsOneWidget);
      await pump(tester, state, const BlacklistScreen());
      expect(find.textContaining('存在无法识别的旧规则'), findsOneWidget);
    },
  );

  testWidgets(
    'multiline editor preserves compound rules and refuses unsupported syntax atomically',
    (tester) async {
      final state = await container(rules: []);
      await pump(tester, state, const BlacklistScreen());
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'young -rating:s\ngore');
      await tester.tap(find.widgetWithText(ElevatedButton, '添加'));
      await tester.pumpAndSettle();
      expect(state.read(settingsProvider).blacklistedTags, [
        'young -rating:s',
        'gore',
      ]);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'new_tag\npool:1');
      await tester.tap(find.widgetWithText(ElevatedButton, '添加'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('当前不支持元标签'), findsOneWidget);
      expect(state.read(settingsProvider).blacklistedTags, [
        'young -rating:s',
        'gore',
      ]);
    },
  );
}
