import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_e621_viewer/core/constants/pref_keys.dart';
import 'package:flutter_e621_viewer/features/download/providers/download_list_provider.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';
import 'package:flutter_e621_viewer/features/posts/providers/post_list_provider.dart';
import 'package:flutter_e621_viewer/features/posts/repositories/post_repository.dart';
import 'package:flutter_e621_viewer/features/search/providers/search_history_provider.dart';
import 'package:flutter_e621_viewer/features/settings/providers/settings_provider.dart';

class _PendingRequest {
  _PendingRequest(this.tags, this.page, this.limit, this.cancelToken);
  final String tags;
  final int page;
  final int limit;
  final CancelToken? cancelToken;
  final result = Completer<List<E621Post>>();
}

/// Deliberately ignores cancellation, simulating a response already decoded
/// before its cancel signal arrives. Generation checks must still reject it.
class _ControlledRepository extends PostRepository {
  _ControlledRepository() : super(Dio());
  final requests = <_PendingRequest>[];
  final countTokens = <CancelToken?>[];
  final countCompleters = <Completer<int>>[];
  bool holdCount = false;

  @override
  Future<List<E621Post>> getPosts({
    required String tags,
    int page = 1,
    int limit = 75,
    CancelToken? cancelToken,
  }) {
    final pending = _PendingRequest(tags, page, limit, cancelToken);
    requests.add(pending);
    return pending.result.future;
  }

  @override
  Future<int> fetchTotalPostCount({
    required String tags,
    CancelToken? cancelToken,
  }) {
    countTokens.add(cancelToken);
    if (holdCount) {
      final pending = Completer<int>();
      countCompleters.add(pending);
      return pending.future;
    }
    return Future.value(20);
  }

  void finishPending() {
    for (final request in requests) {
      if (!request.result.isCompleted) request.result.complete([]);
    }
  }
}

E621Post _post(int id, {List<String> tags = const []}) => E621Post(
  id: id,
  createdAt: '2026-01-01T00:00:00Z',
  file: const PostFile(
    width: 10,
    height: 10,
    ext: 'jpg',
    size: 1,
    md5: 'test',
    url: 'https://example.test/file.jpg',
  ),
  preview: const PostPreview(width: 10, height: 10),
  score: const PostScore(up: 0, down: 0, total: 0),
  tags: PostTags(general: tags),
  rating: 's',
  favCount: 0,
  flags: const PostFlags(pending: false, flagged: false, deleted: false),
);

Future<void> _flush() => Future<void>.delayed(Duration.zero);

class _Harness {
  _Harness(this.container, this.download);
  final ProviderContainer container;
  final bool download;

  Future<void> load({bool isRefresh = false, int? targetPage}) => download
      ? container
            .read(downloadListProvider.notifier)
            .loadPosts(isRefresh: isRefresh, targetPage: targetPage)
      : container
            .read(postListProvider.notifier)
            .loadPosts(isRefresh: isRefresh, targetPage: targetPage);
  void search(String query) => download
      ? container.read(downloadListProvider.notifier).search(query)
      : container.read(postListProvider.notifier).search(query);
  List<E621Post> get posts => download
      ? container.read(downloadListProvider).posts
      : container.read(postListProvider).posts;
  String? get error => download
      ? container.read(downloadListProvider).error
      : container.read(postListProvider).error;
  int get page => download
      ? container.read(downloadListProvider).page
      : container.read(postListProvider).page;
  bool get isLoading => download
      ? container.read(downloadListProvider).isLoading
      : container.read(postListProvider).isLoading;
  String get displayTags => download
      ? container.read(downloadListProvider).displayTags
      : container.read(postListProvider).displayTags;
}

void main() {
  late ProviderContainer container;
  late _ControlledRepository repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      PrefKeys.pageSize: 2,
      PrefKeys.downloadPageSize: 2,
    });
    final prefs = await SharedPreferences.getInstance();
    repo = _ControlledRepository();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        postRepositoryProvider.overrideWithValue(repo),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    repo.finishPending();
    for (final count in repo.countCompleters) {
      if (!count.isCompleted) count.complete(0);
    }
    await _flush();
  });

  for (final download in [false, true]) {
    final name = download ? 'download' : 'browse';

    test(
      '$name: a new search cancels old requests and rejects late success',
      () async {
        final harness = _Harness(container, download);
        final old = harness.load();
        harness.search('cat order:id rating:s');
        expect(repo.requests.length, 2);
        expect(repo.requests[0].cancelToken!.isCancelled, isTrue);
        expect(
          identical(repo.countTokens[0], repo.requests[0].cancelToken),
          isTrue,
        );
        repo.requests[1].result.complete([_post(2)]);
        await _flush();
        repo.requests[0].result.complete([_post(1)]);
        await old;
        expect(harness.posts.map((post) => post.id), [2]);
        expect(harness.displayTags, 'cat order:id rating:s');
        expect(harness.isLoading, isFalse);
        expect(harness.error, isNull);
        expect(
          container.read(searchHistoryProvider).first,
          harness.displayTags,
        );
      },
    );

    test('$name: late errors cannot overwrite a newer page', () async {
      final harness = _Harness(container, download);
      final old = harness.load(targetPage: 2);
      final latest = harness.load(targetPage: 3);
      repo.requests[1].result.complete([_post(3)]);
      await latest;
      repo.requests[0].result.completeError(StateError('obsolete failure'));
      await old;
      expect(harness.posts.map((post) => post.id), [3]);
      expect(harness.page, 3);
      expect(harness.error, isNull);
    });

    test(
      '$name: changing a query clears old posts and resets its page immediately',
      () async {
        final harness = _Harness(container, download);
        final loaded = harness.load(targetPage: 3);
        repo.requests.single.result.complete([_post(3), _post(4)]);
        await loaded;
        expect(harness.page, 3);
        harness.search('new_query order:id');
        expect(harness.posts, isEmpty);
        expect(harness.page, 1);
        expect(harness.isLoading, isTrue);
        expect(repo.requests.last.page, 1);
      },
    );

    test(
      '$name: dispose cancels transport and ignores late completion',
      () async {
        final harness = _Harness(container, download);
        final pending = harness.load();
        if (download) {
          container.invalidate(downloadListProvider);
        } else {
          container.invalidate(postListProvider);
        }
        await container.pump();
        expect(repo.requests.single.cancelToken!.isCancelled, isTrue);
        repo.requests.single.result.complete([_post(1)]);
        await pending;
      },
    );

    test(
      '$name: restored history updates controls and actual request together',
      () async {
        final harness = _Harness(container, download);
        harness.search(
          'cat order:id -rating:e ( ~type:webm ~type:mp4 ) score:>=100',
        );
        final first = harness.displayTags;
        expect(repo.requests.last.tags, first);
        harness.search('dog order:score');
        expect(harness.displayTags, 'dog order:score');
        harness.search(first);
        expect(harness.displayTags, first);
        expect(repo.requests.last.tags, first);
        expect(harness.displayTags, isNot(contains('rating:s rating:q')));
        expect(container.read(searchHistoryProvider).first, first);
      },
    );
  }

  test(
    'browse: refreshing cancels loadMore; more cannot start during refresh',
    () async {
      final notifier = container.read(postListProvider.notifier);
      final initial = notifier.loadPosts();
      repo.requests[0].result.complete([_post(1), _post(2)]);
      await initial;
      final more = notifier.loadMore();
      final refresh = notifier.reloadCurrentSearch();
      expect(repo.requests[1].cancelToken!.isCancelled, isTrue);
      expect(container.read(postListProvider).isLoadingMore, isFalse);
      await notifier.loadMore();
      expect(repo.requests.length, 3);
      repo.requests[2].result.complete([_post(7), _post(8)]);
      await refresh;
      repo.requests[1].result.complete([_post(3), _post(4)]);
      await more;
      final state = container.read(postListProvider);
      expect(state.posts.map((post) => post.id), [7, 8]);
      expect(state.page, 1);
      expect(state.isLoadingMore, isFalse);
    },
  );

  test('browse: filter changes replace in-flight requests', () async {
    final notifier = container.read(postListProvider.notifier);
    final initial = notifier.loadPosts();
    notifier.setSort('order:id');
    notifier.toggleRating(RatingFilter.safe);
    expect(repo.requests.length, 3);
    expect(
      repo.requests
          .take(2)
          .every((request) => request.cancelToken!.isCancelled),
      isTrue,
    );
    repo.requests[2].result.complete([_post(9)]);
    repo.requests[1].result.complete([_post(2)]);
    repo.requests[0].result.complete([_post(1)]);
    await initial;
    await _flush();
    expect(container.read(postListProvider).posts.single.id, 9);
    expect(repo.requests[2].tags, 'female order:id rating:s');
  });

  test(
    'pending tags do not change paging, refresh, history or download inheritance',
    () async {
      final notifier = container.read(postListProvider.notifier);
      final initial = notifier.loadPosts();
      repo.requests.last.result.complete([_post(1), _post(2)]);
      await initial;
      final applied = repo.requests.last.tags;

      notifier.togglePendingTag('unsubmitted_tag');
      expect(
        container.read(postListProvider).displayTags,
        contains('unsubmitted_tag'),
      );
      final more = notifier.loadMore();
      expect(repo.requests.last.tags, applied);
      repo.requests.last.result.complete([_post(3), _post(4)]);
      await more;

      final refresh = notifier.loadPosts(isRefresh: true);
      expect(repo.requests.last.tags, applied);
      repo.requests.last.result.complete([_post(1), _post(2)]);
      await refresh;

      container.read(downloadListProvider.notifier).initFromBrowse();
      expect(repo.requests.last.tags, applied);
      notifier.setSort('order:id');
      expect(repo.requests.last.tags, 'female order:id');
      expect(container.read(searchHistoryProvider).first, 'female order:id');

      notifier.applyPendingTags();
      expect(repo.requests.last.tags, 'female unsubmitted_tag order:id');
      expect(container.read(postListProvider).pendingTags, isEmpty);
    },
  );

  test(
    'download: blocked posts cannot enter selection or select-all',
    () async {
      container.read(settingsProvider.notifier).addBlacklistTag('blocked');
      final notifier = container.read(downloadListProvider.notifier);
      final load = notifier.loadPosts();
      final blocked = _post(1, tags: ['blocked']);
      final allowed = _post(2);
      repo.requests.single.result.complete([blocked, allowed]);
      await load;
      notifier.toggleSelect(blocked);
      expect(container.read(downloadListProvider).selected, isEmpty);
      notifier.selectAllOnPage();
      expect(container.read(downloadListProvider).selected.keys, [2]);
    },
  );

  test('clearing history and searching the same query records it again', () {
    final harness = _Harness(container, true);
    harness.search('cat order:id');
    expect(container.read(searchHistoryProvider), ['cat order:id']);
    container.read(searchHistoryProvider.notifier).clearHistory();
    expect(container.read(searchHistoryProvider), isEmpty);

    harness.search('cat order:id');
    expect(container.read(searchHistoryProvider), ['cat order:id']);
  });

  test('searching again from another page moves the query back to front', () {
    final browse = _Harness(container, false);
    final download = _Harness(container, true);
    browse.search('alpha order:id');
    download.search('beta order:id');
    expect(container.read(searchHistoryProvider), [
      'beta order:id',
      'alpha order:id',
    ]);

    browse.search('alpha order:id');
    expect(container.read(searchHistoryProvider), [
      'alpha order:id',
      'beta order:id',
    ]);
  });

  test('browse: passive initial load does not create search history', () async {
    final load = container
        .read(postListProvider.notifier)
        .loadPosts(isRefresh: true);
    repo.requests.single.result.complete([_post(1), _post(2)]);
    await load;
    expect(container.read(searchHistoryProvider), isEmpty);
  });

  test(
    'download: inherited browse media query becomes the matching controls',
    () {
      container
          .read(postListProvider.notifier)
          .search('cat order:id ( ~type:webm ~type:mp4 ) -rating:e');
      container.read(downloadListProvider.notifier).initFromBrowse();
      final download = container.read(downloadListProvider);
      expect(download.mediaTypes, {MediaType.video});
      expect(download.ratingFilters, {
        RatingFilter.safe,
        RatingFilter.questionable,
      });
      expect(download.currentTags, 'cat');
      expect(repo.requests.last.tags, download.displayTags);
    },
  );

  for (final download in [false, true]) {
    test(
      '${download ? 'download' : 'browse'}: simple blacklist is sent as a negative tag, compound rules stay local',
      () {
        expect(
          container.read(settingsProvider.notifier).addBlacklistTags([
            'gore',
            'young -rating:s',
          ]),
          isNull,
        );
        final harness = _Harness(container, download);
        harness.search('cat order:id');
        expect(harness.displayTags, 'cat order:id');
        expect(repo.requests.last.tags, 'cat order:id -gore');
        expect(container.read(searchHistoryProvider).first, 'cat order:id');

        container.read(settingsProvider.notifier).updateEnableBlacklist(false);
        harness.search('dog order:id');
        expect(repo.requests.last.tags, 'dog order:id');
      },
    );
  }

  for (final download in [false, true]) {
    final name = download ? 'download' : 'browse';

    test(
      '$name: a fetched page is deduplicated by id, raw length still decides short page',
      () async {
        final harness = _Harness(container, download);
        final load = harness.load(isRefresh: true);
        repo.requests.last.result.complete([_post(1), _post(1)]);
        await load;
        await _flush();
        expect(harness.posts.map((post) => post.id), [1]);
        final hasReachedEnd = download
            ? container.read(downloadListProvider).hasReachedEnd
            : container.read(postListProvider).hasReachedEnd;
        expect(hasReachedEnd, isFalse);
      },
    );

    test(
      '$name: page size change reloads from page 1, display-only settings do not',
      () async {
        final harness = _Harness(container, download);
        if (download) {
          container.read(downloadListProvider.notifier).initFromBrowse();
        } else {
          harness.search('cat order:id');
        }
        await _flush();
        repo.requests.single.result.complete([_post(1), _post(2)]);
        await _flush();
        final before = repo.requests.length;
        final settings = container.read(settingsProvider.notifier);
        if (download) {
          settings.updateDownloadPreviewHeight(180);
          settings.updateDownloadWorksPerRow(3);
        } else {
          settings.updatePreviewHeight(180);
          settings.updateWorksPerRow(3);
        }
        await _flush();
        expect(repo.requests.length, before);

        if (download) {
          settings.updateDownloadPageSize(3);
          container.read(downloadListProvider.notifier).reloadCurrentSearch();
        } else {
          settings.updatePageSize(3);
          container.read(postListProvider.notifier).reloadCurrentSearch();
        }
        await _flush();
        expect(repo.requests.length, before + 1);
        expect(repo.requests.last.page, 1);
        expect(repo.requests.last.limit, 3);
        expect(harness.posts, isEmpty);
      },
    );

    test('$name: posts appear before the slow total count finishes', () async {
      repo.holdCount = true;
      final harness = _Harness(container, download);
      final load = harness.load(isRefresh: true);
      repo.requests.single.result.complete([_post(1), _post(2)]);
      await load;
      await _flush();
      expect(harness.posts.map((post) => post.id), [1, 2]);
      expect(harness.isLoading, isFalse);
      final totalPages = download
          ? container.read(downloadListProvider).totalPages
          : container.read(postListProvider).totalPages;
      expect(totalPages, 0);
      expect(repo.countCompleters, hasLength(1));

      repo.countCompleters.single.complete(20);
      await _flush();
      final updatedPages = download
          ? container.read(downloadListProvider).totalPages
          : container.read(postListProvider).totalPages;
      expect(updatedPages, 10);
    });
  }

  test('browse: infinite mode skips the HTML total count request', () async {
    SharedPreferences.setMockInitialValues({
      PrefKeys.pageSize: 2,
      PrefKeys.browseMode: BrowseMode.infinite.index,
    });
    final prefs = await SharedPreferences.getInstance();
    final localRepo = _ControlledRepository();
    final localContainer = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        postRepositoryProvider.overrideWithValue(localRepo),
      ],
    );
    addTearDown(localContainer.dispose);
    final load = localContainer
        .read(postListProvider.notifier)
        .loadPosts(isRefresh: true);
    localRepo.requests.single.result.complete([_post(1)]);
    await load;
    await _flush();
    expect(localRepo.countTokens, isEmpty);
  });

  test('browse: a stale total count cannot overwrite a newer query', () async {
    repo.holdCount = true;
    final notifier = container.read(postListProvider.notifier);
    final first = notifier.loadPosts(isRefresh: true);
    repo.requests[0].result.complete([_post(1), _post(2)]);
    await first;
    await _flush();
    final oldCount = repo.countCompleters[0];

    notifier.search('dog order:id');
    repo.requests[1].result.complete([_post(3), _post(4)]);
    await _flush();
    oldCount.complete(1000);
    await _flush();
    expect(container.read(postListProvider).totalPages, 0);

    repo.countCompleters[1].complete(20);
    await _flush();
    expect(container.read(postListProvider).totalPages, 10);
  });

  test(
    'browse: switching to infinite reloads page 1 without a count request',
    () async {
      final notifier = container.read(postListProvider.notifier);
      final initial = notifier.loadPosts(isRefresh: true);
      repo.requests[0].result.complete([_post(1), _post(2)]);
      await initial;
      await _flush();
      expect(repo.countTokens, hasLength(1));

      container
          .read(settingsProvider.notifier)
          .updateBrowseMode(BrowseMode.infinite);
      notifier.reloadCurrentSearch();
      await _flush();
      expect(repo.requests, hasLength(2));
      expect(repo.requests.last.page, 1);
      expect(repo.countTokens, hasLength(1));
      expect(container.read(postListProvider).posts, isEmpty);
    },
  );

  test(
    'browse: loadMore deduplicates a page containing repeated ids',
    () async {
      final notifier = container.read(postListProvider.notifier);
      final initial = notifier.loadPosts(isRefresh: true);
      repo.requests[0].result.complete([_post(1), _post(2)]);
      await initial;
      await _flush();
      final more = notifier.loadMore();
      repo.requests[1].result.complete([_post(3), _post(3)]);
      await more;
      await _flush();
      expect(container.read(postListProvider).posts.map((post) => post.id), [
        1,
        2,
        3,
      ]);
    },
  );

  test(
    'browse: append failure keeps posts and can be retried explicitly',
    () async {
      final notifier = container.read(postListProvider.notifier);
      final initial = notifier.loadPosts(isRefresh: true);
      repo.requests[0].result.complete([_post(1), _post(2)]);
      await initial;
      await _flush();

      final more = notifier.loadMore();
      repo.requests[1].result.completeError(StateError('offline'));
      await more;
      await _flush();
      var state = container.read(postListProvider);
      expect(state.posts.map((post) => post.id), [1, 2]);
      expect(state.isLoadingMore, isFalse);
      expect(state.error, isNotNull);

      final requestsBeforeRetry = repo.requests.length;
      await notifier.loadMore();
      expect(repo.requests.length, requestsBeforeRetry);
      final retry = notifier.retryLoadMore();
      expect(repo.requests.length, requestsBeforeRetry + 1);
      repo.requests.last.result.complete([_post(3)]);
      await retry;
      await _flush();

      state = container.read(postListProvider);
      expect(state.posts.map((post) => post.id), [1, 2, 3]);
      expect(state.error, isNull);
      expect(state.page, 2);
    },
  );

  test(
    'download: removing successful items keeps failed or unselected items selected',
    () async {
      final notifier = container.read(downloadListProvider.notifier);
      final load = notifier.loadPosts(isRefresh: true);
      repo.requests.single.result.complete([_post(1), _post(2)]);
      await load;
      await _flush();
      final posts = container.read(downloadListProvider).posts;
      notifier.toggleSelect(posts[0]);
      notifier.toggleSelect(posts[1]);
      expect(container.read(downloadListProvider).selected.keys, [1, 2]);

      notifier.removeFromSelection({1});
      expect(container.read(downloadListProvider).selected.keys, [2]);
      notifier.removeFromSelection({99});
      expect(container.read(downloadListProvider).selected.keys, [2]);
    },
  );
}
