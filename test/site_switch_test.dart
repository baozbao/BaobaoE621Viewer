import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_e621_viewer/core/constants/pref_keys.dart';
import 'package:flutter_e621_viewer/core/theme/app_theme.dart';
import 'package:flutter_e621_viewer/features/download/providers/download_list_provider.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';
import 'package:flutter_e621_viewer/features/posts/providers/post_list_provider.dart';
import 'package:flutter_e621_viewer/features/posts/repositories/post_repository.dart';
import 'package:flutter_e621_viewer/features/settings/providers/settings_provider.dart';
import 'package:flutter_e621_viewer/core/network/api_client.dart';

class _PendingRequest {
  _PendingRequest(this.site, this.tags, this.page, this.cancelToken);
  final String site;
  final String tags;
  final int page;
  final CancelToken? cancelToken;
  final result = Completer<List<E621Post>>();
}

class _SiteRepository extends PostRepository {
  _SiteRepository(this.site) : super(Dio());
  final String Function() site;
  final requests = <_PendingRequest>[];

  @override
  Future<List<E621Post>> getPosts({
    required String tags,
    int page = 1,
    int limit = 75,
    CancelToken? cancelToken,
  }) {
    final request = _PendingRequest(site(), tags, page, cancelToken);
    requests.add(request);
    return request.result.future;
  }

  @override
  Future<int> fetchTotalPostCount({
    required String tags,
    CancelToken? cancelToken,
  }) async => 0;
}

E621Post _post(int id) => E621Post(
  id: id,
  createdAt: '2026-01-01',
  file: PostFile(
    width: 1,
    height: 1,
    ext: 'jpg',
    size: 3,
    md5: 'test',
    url: 'https://example.test/$id.jpg',
  ),
  preview: const PostPreview(width: 1, height: 1),
  score: const PostScore(up: 0, down: 0, total: 0),
  tags: const PostTags(general: ['cat']),
  rating: 's',
  favCount: 0,
  flags: const PostFlags(pending: false, flagged: false, deleted: false),
);

Future<void> _flush() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late ProviderContainer container;
  late _SiteRepository repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      PrefKeys.siteHost: 'e621.net',
      PrefKeys.pageSize: 2,
      PrefKeys.downloadPageSize: 2,
    });
    final prefs = await SharedPreferences.getInstance();
    late ProviderContainer state;
    repo = _SiteRepository(() => state.read(settingsProvider).siteHost);
    state = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        postRepositoryProvider.overrideWithValue(repo),
      ],
    );
    container = state;
  });

  tearDown(() async {
    container.dispose();
    for (final request in repo.requests) {
      if (!request.result.isCompleted) request.result.complete(const []);
    }
    await _flush();
  });

  void switchSite(String host) {
    container.read(settingsProvider.notifier).updateSiteHost(host);
    container.read(postListProvider.notifier).reloadForSiteChange();
    container.read(downloadListProvider.notifier).reloadForSiteChange();
  }

  test(
    'browse: site switch cancels pending page, clears old state and reloads new site',
    () async {
      final browse = container.read(postListProvider.notifier);
      browse.search('cat order:id rating:s');
      await _flush();
      expect(repo.requests.single.site, 'e621.net');
      expect(repo.requests.single.page, 1);

      repo.requests.single.result.complete([_post(1), _post(2)]);
      await _flush();
      expect(container.read(postListProvider).posts.map((post) => post.id), [
        1,
        2,
      ]);

      final page2 = browse.loadPosts(targetPage: 2);
      await _flush();
      final oldPage = repo.requests[1];
      expect(oldPage.site, 'e621.net');
      expect(oldPage.page, 2);
      browse.togglePendingTag('unsubmitted');
      expect(container.read(postListProvider).pendingTags, ['unsubmitted']);

      switchSite('e926.net');
      await _flush();

      expect(oldPage.cancelToken!.isCancelled, isTrue);
      expect(repo.requests, hasLength(3));
      final refreshed = repo.requests.last;
      expect(refreshed.site, 'e926.net');
      expect(refreshed.page, 1);
      expect(refreshed.tags, 'cat order:id rating:s');

      final state = container.read(postListProvider);
      expect(state.posts, isEmpty);
      expect(state.page, 1);
      expect(state.isLoading, isTrue);
      expect(state.pendingTags, isEmpty);
      expect(state.currentTags, 'cat');
      expect(state.currentSort, 'order:id');
      expect(state.ratingFilters, {RatingFilter.safe});

      refreshed.result.complete([_post(9)]);
      await _flush();
      oldPage.result.complete([_post(3)]);
      await page2;
      await _flush();

      final after = container.read(postListProvider);
      expect(after.posts.map((post) => post.id), [9]);
      expect(after.page, 1);
      expect(after.error, isNull);
    },
  );

  test(
    'download: site switch clears selection and reloads its own query on new site',
    () async {
      container.read(postListProvider.notifier);
      final download = container.read(downloadListProvider.notifier);
      download.initFromBrowse();
      await _flush();
      expect(container.read(downloadListProvider).initialized, isTrue);

      download.search('dog order:id');
      await _flush();
      final ownQuery = repo.requests
          .where((r) => r.tags == 'dog order:id')
          .toList();
      expect(ownQuery, hasLength(1));
      expect(ownQuery.single.site, 'e621.net');
      ownQuery.single.result.complete([_post(5)]);
      await _flush();

      final selected = container.read(downloadListProvider).posts.single;
      download.toggleSelect(selected);
      expect(container.read(downloadListProvider).selected.keys, [5]);

      final page2 = download.loadPosts(targetPage: 2);
      await _flush();
      final oldPage = repo.requests
          .where((r) => r.tags == 'dog order:id' && r.page == 2)
          .single;
      expect(oldPage.site, 'e621.net');

      switchSite('e926.net');
      await _flush();

      expect(oldPage.cancelToken!.isCancelled, isTrue);
      final refreshed = repo.requests
          .where((r) => r.tags == 'dog order:id' && r.site == 'e926.net')
          .single;
      expect(refreshed.page, 1);

      final state = container.read(downloadListProvider);
      expect(state.posts, isEmpty);
      expect(state.selected, isEmpty);
      expect(state.page, 1);
      expect(state.initialized, isTrue);
      expect(state.currentTags, 'dog');

      refreshed.result.complete([_post(9)]);
      await _flush();
      oldPage.result.complete([_post(3)]);
      await page2;
      await _flush();

      final after = container.read(downloadListProvider);
      expect(after.posts.map((post) => post.id), [9]);
      expect(after.selected, isEmpty);
      expect(after.page, 1);
    },
  );

  test(
    'download list before first open: site switch does not prefetch it',
    () async {
      final browse = container.read(postListProvider.notifier);
      browse.search('cat order:id');
      await _flush();
      repo.requests.single.result.complete([_post(1)]);
      await _flush();

      switchSite('e926.net');
      await _flush();
      final beforeOpen = repo.requests
          .where((r) => r.site == 'e926.net')
          .toList();
      expect(beforeOpen, hasLength(1));
      expect(beforeOpen.single.tags, 'cat order:id');
      expect(beforeOpen.single.page, 1);

      final downloadState = container.read(downloadListProvider);
      expect(downloadState.initialized, isFalse);
      expect(downloadState.posts, isEmpty);
      expect(repo.requests.where((r) => r.site == 'e926.net'), hasLength(1));

      container.read(downloadListProvider.notifier).initFromBrowse();
      await _flush();
      final inherited = repo.requests
          .where((r) => r.site == 'e926.net' && r.tags == 'cat order:id')
          .toList();
      expect(inherited, hasLength(2));
    },
  );

  test(
    'display-only settings do not rebuild Dio; a site switch does',
    () async {
      final before = container.read(dioProvider);
      container.read(settingsProvider.notifier).updatePreviewHeight(180);
      expect(identical(container.read(dioProvider), before), isTrue);
      container
          .read(settingsProvider.notifier)
          .updateThemeVariant(AppThemeVariant.dark);
      expect(identical(container.read(dioProvider), before), isTrue);

      container.read(settingsProvider.notifier).updateSiteHost('e926.net');
      expect(identical(container.read(dioProvider), before), isFalse);
    },
  );
}
