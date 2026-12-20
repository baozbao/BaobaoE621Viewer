import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/e621_post.dart';
import '../repositories/post_repository.dart';
import '../../settings/providers/settings_provider.dart';
import '../../settings/providers/blacklist_provider.dart';
import '../../search/providers/search_history_provider.dart';
import '../../search/models/search_query.dart';
import '../../../core/utils/error_messages.dart';

export '../../search/models/search_query.dart' show RatingFilter, RatingFilterX;

List<E621Post> dedupePostsById(Iterable<E621Post> posts, [Set<int>? seen]) {
  final ids = seen ?? <int>{};
  final result = <E621Post>[];
  for (final post in posts) {
    if (ids.add(post.id)) result.add(post);
  }
  return result;
}

class PostListState {
  final List<E621Post> posts;
  final bool isLoading;
  final bool isLoadingMore;
  final String? error;
  final int page;
  final int totalPages; // 0 = unknown
  final String currentTags;
  final String currentSort;
  final Set<RatingFilter> ratingFilters;

  /// 详情页暂选、尚未随搜索生效的标签（返回主页时按设置决定是否自动应用）。
  final List<String> pendingTags;
  final bool hasReachedEnd;

  PostListState({
    this.posts = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.page = 1,
    this.totalPages = 0,
    this.currentTags = 'female',
    this.currentSort = 'order:score',
    this.ratingFilters = const {},
    this.pendingTags = const [],
    this.hasReachedEnd = false,
  });

  PostListState copyWith({
    List<E621Post>? posts,
    bool? isLoading,
    bool? isLoadingMore,
    String? error,
    int? page,
    int? totalPages,
    String? currentTags,
    String? currentSort,
    Set<RatingFilter>? ratingFilters,
    List<String>? pendingTags,
    bool? hasReachedEnd,
  }) {
    return PostListState(
      posts: posts ?? this.posts,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: error, // 显式覆盖：null 表示清除错误
      page: page ?? this.page,
      totalPages: totalPages ?? this.totalPages,
      currentTags: currentTags ?? this.currentTags,
      currentSort: currentSort ?? this.currentSort,
      ratingFilters: ratingFilters ?? this.ratingFilters,
      pendingTags: pendingTags ?? this.pendingTags,
      hasReachedEnd: hasReachedEnd ?? this.hasReachedEnd,
    );
  }

  String get requestTags => SearchQuery(
    tags: currentTags,
    sort: currentSort,
    ratings: ratingFilters,
  ).serialize();

  /// 暂选标签只在输入框展示，提交前不参与请求或历史。
  String get displayTags => SearchQuery(
    tags: [currentTags, ...pendingTags].join(' '),
    sort: currentSort,
    ratings: ratingFilters,
  ).serialize();

  PostListState withTotalPages(int value) => PostListState(
    posts: posts,
    isLoading: isLoading,
    isLoadingMore: isLoadingMore,
    error: error,
    page: page,
    totalPages: value,
    currentTags: currentTags,
    currentSort: currentSort,
    ratingFilters: ratingFilters,
    pendingTags: pendingTags,
    hasReachedEnd: hasReachedEnd,
  );
}

class PostListNotifier extends Notifier<PostListState> {
  CancelToken? _requestCancelToken;
  int _requestId = 0;
  bool _disposed = false;

  @override
  PostListState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _requestId++;
      _requestCancelToken?.cancel('Post list disposed');
    });
    return PostListState();
  }

  String _buildTags() {
    final query = state.requestTags;
    final blacklist = ref.read(blacklistMatcherProvider);
    if (!blacklist.enabled || blacklist.serverExcludedTags.isEmpty) {
      return query;
    }
    final exclusions = blacklist.serverExcludedTags
        .map((tag) => '-$tag')
        .join(' ');
    return query.isEmpty ? exclusions : '$query $exclusions';
  }

  CancelToken _startRequest() {
    _requestCancelToken?.cancel('Superseded by a newer post query');
    _requestId++;
    return _requestCancelToken = CancelToken();
  }

  bool _isCurrent(int requestId) => !_disposed && requestId == _requestId;

  Future<void> loadPosts({bool isRefresh = false, int? targetPage}) async {
    final repo = ref.read(postRepositoryProvider);
    final settings = ref.read(settingsProvider);
    final pageToLoad = targetPage ?? (isRefresh ? 1 : state.page);
    final previousTotalPages = state.totalPages;
    final tagsString = _buildTags();
    final cancelToken = _startRequest();
    final requestId = _requestId;
    final shouldCount =
        settings.browseMode == BrowseMode.paged &&
        (isRefresh || pageToLoad == 1);
    final countFuture = shouldCount
        ? _safeTotalCount(
            repo.fetchTotalPostCount(
              tags: tagsString,
              cancelToken: cancelToken,
            ),
          )
        : null;

    state = state.copyWith(isLoading: true, isLoadingMore: false, error: null);

    try {
      final rawPosts = await repo.getPosts(
        tags: tagsString,
        page: pageToLoad,
        limit: settings.pageSize,
        cancelToken: cancelToken,
      );
      if (!_isCurrent(requestId)) return;

      final fetchedPosts = dedupePostsById(rawPosts);
      final shortPage =
          rawPosts.isNotEmpty && rawPosts.length < settings.pageSize;
      final emptyPastEnd = rawPosts.isEmpty && pageToLoad > 1;
      int totalPages = previousTotalPages;
      if (shortPage) {
        totalPages = pageToLoad;
      } else if (emptyPastEnd) {
        totalPages = pageToLoad - 1;
      }

      state = state.copyWith(
        posts: fetchedPosts,
        page: pageToLoad,
        totalPages: totalPages,
        isLoading: false,
        hasReachedEnd: rawPosts.length < settings.pageSize,
      );

      if (countFuture != null && rawPosts.length == settings.pageSize) {
        _applyTotalCount(countFuture, requestId, settings.pageSize, pageToLoad);
      }
    } catch (e) {
      if (!_isCurrent(requestId)) return;
      state = state.copyWith(isLoading: false, error: humanizeError(e));
    }
  }

  Future<int> _safeTotalCount(Future<int> future) async {
    try {
      return await future;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _applyTotalCount(
    Future<int> future,
    int requestId,
    int pageSize,
    int pageToLoad,
  ) async {
    final count = await future;
    if (!_isCurrent(requestId) || count <= 0) return;
    final pages = min(750, max(pageToLoad, (count / pageSize).ceil()));
    if (pages == state.totalPages) return;
    state = state.withTotalPages(pages);
  }

  /// 无限滚动追加下一页（A3）。与分页模式共用同一份数据。
  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || state.hasReachedEnd) return;
    if (state.error != null) return;

    final repo = ref.read(postRepositoryProvider);
    final settings = ref.read(settingsProvider);
    final nextPage = state.page + 1;
    final tagsString = _buildTags();
    final cancelToken = _startRequest();
    final requestId = _requestId;

    state = state.copyWith(isLoadingMore: true);

    try {
      final fetched = await repo.getPosts(
        tags: tagsString,
        page: nextPage,
        limit: settings.pageSize,
        cancelToken: cancelToken,
      );
      if (!_isCurrent(requestId)) return;

      final existingIds = state.posts.map((post) => post.id).toSet();
      final additions = dedupePostsById(fetched, existingIds);
      final merged = [...state.posts, ...additions];

      state = state.copyWith(
        posts: merged,
        page: nextPage,
        isLoadingMore: false,
        hasReachedEnd: fetched.length < settings.pageSize,
      );
    } catch (e) {
      if (!_isCurrent(requestId)) return;
      // 出错后暂停自动触底加载，等用户明确点重试，避免连续请求风暴。
      state = state.copyWith(isLoadingMore: false, error: humanizeError(e));
    }
  }

  Future<void> retryLoadMore() async {
    if (state.error == null || state.isLoading || state.isLoadingMore) return;
    state = state.copyWith(isLoadingMore: false, error: null);
    await loadMore();
  }

  Future<void> reloadCurrentSearch() async {
    state = state.copyWith(
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
      error: null,
    );
    await loadPosts(isRefresh: true);
  }

  /// 站点变了但用户当前搜索不变；旧站结果、暂选标签和在途请求必须归零。
  void reloadForSiteChange() {
    state = state.copyWith(
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
      pendingTags: const [],
      error: null,
    );
    loadPosts(isRefresh: true);
  }

  void search(String tags) {
    final query = SearchQuery.parse(
      tags,
      currentSort: state.currentSort,
      currentRatings: state.ratingFilters,
    );

    state = state.copyWith(
      currentTags: query.tags,
      currentSort: query.sort,
      ratingFilters: query.ratings,
      posts: [],
      page: 1,
      // 提交搜索时输入框文本已包含暂选标签，统一并入 currentTags。
      pendingTags: const [],
      totalPages: 0,
      hasReachedEnd: false,
    );
    _recordSearch();
    loadPosts(isRefresh: true);
  }

  /// 详情页点标签：暂选/取消（不立即搜索、不返回主页）。
  void togglePendingTag(String tag) {
    final next = <String>[...state.pendingTags];
    if (next.contains(tag)) {
      next.remove(tag);
    } else {
      next.add(tag);
    }
    state = state.copyWith(pendingTags: next);
  }

  /// 应用暂选标签：并入当前搜索并刷新（返回主页时按设置调用）。
  void applyPendingTags() {
    if (state.pendingTags.isEmpty) return;
    final merged = {
      ...tokenizeSearchQuery(state.currentTags),
      ...state.pendingTags,
    }.toList();
    state = state.copyWith(
      currentTags: merged.join(' '),
      pendingTags: const [],
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
    );
    _recordSearch();
    loadPosts(isRefresh: true);
  }

  /// 把当前「实际请求串」（用户标签 + 排序 + 评级）记入搜索历史。
  /// 排序/评级变化时也调用 —— 历史与请求保持同步。
  void _recordSearch() {
    final display = state.requestTags.trim();
    if (display.isEmpty) return;
    final history = ref.read(searchHistoryProvider);
    if (history.isEmpty || history.first != display) {
      ref.read(searchHistoryProvider.notifier).addSearch(display);
    }
  }

  void setSort(String sortParam) {
    if (state.currentSort == sortParam) return;
    state = state.copyWith(
      currentSort: sortParam,
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
    );
    _recordSearch();
    loadPosts(isRefresh: true);
  }

  void toggleRating(RatingFilter rating) {
    final next = Set<RatingFilter>.from(state.ratingFilters);
    if (next.contains(rating)) {
      next.remove(rating);
    } else {
      next.add(rating);
    }
    state = state.copyWith(
      ratingFilters: next,
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
    );
    _recordSearch();
    loadPosts(isRefresh: true);
  }

  void clearRatingFilters() {
    if (state.ratingFilters.isEmpty) return;
    state = state.copyWith(
      ratingFilters: {},
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
    );
    _recordSearch();
    loadPosts(isRefresh: true);
  }
}

final postListProvider = NotifierProvider<PostListNotifier, PostListState>(() {
  return PostListNotifier();
});
