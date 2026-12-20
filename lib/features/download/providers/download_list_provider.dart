import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../posts/models/e621_post.dart';
import '../../posts/providers/post_list_provider.dart';
import '../../posts/repositories/post_repository.dart';
import '../../settings/providers/settings_provider.dart';
import '../../settings/providers/blacklist_provider.dart';
import '../../search/providers/search_history_provider.dart';
import '../../search/models/search_query.dart';
import '../../../core/utils/error_messages.dart';

export '../../search/models/search_query.dart'
    show MediaType, mediaTypeFilterTags;

/// 下载页状态：与浏览页同构（独立搜索条件），额外带多选集合。
class DownloadListState {
  final List<E621Post> posts;
  final bool isLoading;
  final bool isLoadingMore;
  final String? error;
  final int page;
  final int totalPages; // 0 = unknown
  final String currentTags;
  final String currentSort;
  final Set<RatingFilter> ratingFilters;

  /// 媒体类型过滤：空或两者都选 = 不过滤。
  final Set<MediaType> mediaTypes;

  /// 已选中的帖子（按选择顺序）。用 Map 存完整对象：
  /// 翻页后上一页的帖子已不在 [posts] 里，但选中集合必须跨页存活。
  final Map<int, E621Post> selected;
  final bool hasReachedEnd;

  /// 是否已从浏览页继承过搜索条件（只继承一次）。
  final bool initialized;

  DownloadListState({
    this.posts = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.page = 1,
    this.totalPages = 0,
    this.currentTags = '',
    this.currentSort = 'order:score',
    this.ratingFilters = const {},
    this.mediaTypes = const {},
    this.selected = const {},
    this.hasReachedEnd = false,
    this.initialized = false,
  });

  DownloadListState copyWith({
    List<E621Post>? posts,
    bool? isLoading,
    bool? isLoadingMore,
    String? error,
    int? page,
    int? totalPages,
    String? currentTags,
    String? currentSort,
    Set<RatingFilter>? ratingFilters,
    Set<MediaType>? mediaTypes,
    Map<int, E621Post>? selected,
    bool? hasReachedEnd,
    bool? initialized,
  }) {
    return DownloadListState(
      posts: posts ?? this.posts,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: error,
      page: page ?? this.page,
      totalPages: totalPages ?? this.totalPages,
      currentTags: currentTags ?? this.currentTags,
      currentSort: currentSort ?? this.currentSort,
      ratingFilters: ratingFilters ?? this.ratingFilters,
      mediaTypes: mediaTypes ?? this.mediaTypes,
      selected: selected ?? this.selected,
      hasReachedEnd: hasReachedEnd ?? this.hasReachedEnd,
      initialized: initialized ?? this.initialized,
    );
  }

  String get displayTags => SearchQuery(
    tags: currentTags,
    sort: currentSort,
    ratings: ratingFilters,
    mediaTypes: mediaTypes,
  ).serialize();

  /// 已选帖子（按选择顺序）。
  List<E621Post> get selectedPosts => selected.values.toList();

  /// 预估总体积（原文件大小之和；视频转 mp4 时实际会小一些）。
  int get selectedBytes =>
      selected.values.fold(0, (sum, p) => sum + p.file.size);

  DownloadListState withTotalPages(int value) => DownloadListState(
    posts: posts,
    isLoading: isLoading,
    isLoadingMore: isLoadingMore,
    error: error,
    page: page,
    totalPages: value,
    currentTags: currentTags,
    currentSort: currentSort,
    ratingFilters: ratingFilters,
    mediaTypes: mediaTypes,
    selected: selected,
    hasReachedEnd: hasReachedEnd,
    initialized: initialized,
  );
}

class DownloadListNotifier extends Notifier<DownloadListState> {
  CancelToken? _requestCancelToken;
  int _requestId = 0;
  bool _disposed = false;

  @override
  DownloadListState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _requestId++;
      _requestCancelToken?.cancel('Download list disposed');
    });
    return DownloadListState();
  }

  /// 首次进入下载页时从浏览页继承搜索条件（只执行一次）。
  /// 之后两页状态完全独立。
  void initFromBrowse() {
    if (state.initialized) return;
    final browse = ref.read(postListProvider);
    final query = SearchQuery.parse(browse.requestTags, parseMediaTypes: true);
    state = state.copyWith(
      currentTags: query.tags,
      currentSort: query.sort,
      ratingFilters: query.ratings,
      mediaTypes: query.mediaTypes,
      initialized: true,
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
    );
    loadPosts(isRefresh: true);
  }

  String _buildTags() {
    final query = state.displayTags;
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
    _requestCancelToken?.cancel('Superseded by a newer download query');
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
    final shouldCount = isRefresh || pageToLoad == 1;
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
        limit: settings.downloadPageSize,
        cancelToken: cancelToken,
      );
      if (!_isCurrent(requestId)) return;

      final fetchedPosts = dedupePostsById(rawPosts);
      final shortPage =
          rawPosts.isNotEmpty && rawPosts.length < settings.downloadPageSize;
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
        hasReachedEnd: rawPosts.length < settings.downloadPageSize,
      );

      if (countFuture != null && rawPosts.length == settings.downloadPageSize) {
        _applyTotalCount(
          countFuture,
          requestId,
          settings.downloadPageSize,
          pageToLoad,
        );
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

  /// 站点变化后保留下载页自己的查询，但旧站帖子、选择和当前请求全部作废。
  /// 没打开过下载页时不在这里加载，避免无意义的预取。
  void reloadForSiteChange() {
    if (!state.initialized) return;
    state = state.copyWith(
      posts: [],
      selected: {},
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
      error: null,
    );
    loadPosts(isRefresh: true);
  }

  void search(String tags) {
    final query = SearchQuery.parse(
      tags,
      currentSort: state.currentSort,
      currentRatings: state.ratingFilters,
      currentMediaTypes: state.mediaTypes,
      parseMediaTypes: true,
    );

    state = state.copyWith(
      currentTags: query.tags,
      currentSort: query.sort,
      ratingFilters: query.ratings,
      mediaTypes: query.mediaTypes,
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
    );
    _recordSearch();
    loadPosts(isRefresh: true);
  }

  /// 把当前「实际请求串」（标签 + 排序 + 评级 + 类型）记入历史。
  void _recordSearch() {
    final display = state.displayTags.trim();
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

  void clearMediaTypes() {
    if (state.mediaTypes.isEmpty) return;
    state = state.copyWith(
      mediaTypes: {},
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
    );
    _recordSearch();
    loadPosts(isRefresh: true);
  }

  void toggleMediaType(MediaType type) {
    final next = Set<MediaType>.from(state.mediaTypes);
    if (next.contains(type)) {
      next.remove(type);
    } else {
      next.add(type);
    }
    state = state.copyWith(
      mediaTypes: next,
      posts: [],
      page: 1,
      totalPages: 0,
      hasReachedEnd: false,
    );
    _recordSearch();
    loadPosts(isRefresh: true);
  }

  // ---- 多选 ----

  void toggleSelect(E621Post post) {
    final next = Map<int, E621Post>.from(state.selected);
    if (next.containsKey(post.id)) {
      next.remove(post.id);
    } else {
      if (post.file.url == null ||
          ref.read(blacklistMatcherProvider).isBlocked(post)) {
        return;
      }
      next[post.id] = post;
    }
    state = state.copyWith(selected: next);
  }

  /// 全选本页（有下载地址的帖子）。
  void selectAllOnPage() {
    final next = Map<int, E621Post>.from(state.selected);
    final blacklist = ref.read(blacklistMatcherProvider);
    for (final p in state.posts) {
      if (p.file.url != null && !blacklist.isBlocked(p)) next[p.id] = p;
    }
    state = state.copyWith(selected: next);
  }

  void clearSelection() {
    if (state.selected.isEmpty) return;
    state = state.copyWith(selected: {});
  }

  /// 批量下载后只移出已经确认成功的项；失败、取消和未开始项继续保留。
  void removeFromSelection(Iterable<int> ids) {
    if (state.selected.isEmpty) return;
    final next = Map<int, E621Post>.from(state.selected);
    var changed = false;
    for (final id in ids) {
      if (next.remove(id) != null) changed = true;
    }
    if (changed) state = state.copyWith(selected: next);
  }
}

final downloadListProvider =
    NotifierProvider<DownloadListNotifier, DownloadListState>(() {
      return DownloadListNotifier();
    });
