import 'dart:developer';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../models/e621_post.dart';

final postRepositoryProvider = Provider<PostRepository>((ref) {
  return PostRepository(ref.watch(dioProvider));
});

class PostRepository {
  final Dio _dio;

  PostRepository(this._dio);

  /// HTTP 200 只说明请求成功，不说明响应体一定是合法的帖子列表。
  /// e621 当前接口直接返回帖子数组，旧接口返回 `{posts: [...]}`；两种都兼容。
  List<E621Post> _parsePosts(dynamic data) {
    final dynamic rawPosts = data is List
        ? data
        : data is Map && data['posts'] is List
        ? data['posts']
        : null;
    if (rawPosts is! List) {
      throw const FormatException('接口返回的数据格式异常，请稍后重试');
    }
    try {
      return rawPosts.map((raw) {
        if (raw is! Map) {
          throw const FormatException('接口返回的数据格式异常，请稍后重试');
        }
        final post = Map<String, dynamic>.from(raw);
        return E621Post.fromJson(
          post['files'] is Map ? _normalizeNewPost(post) : post,
        );
      }).toList();
    } on TypeError {
      throw const FormatException('接口返回的数据格式异常，请稍后重试');
    }
  }

  /// 当前 e621 把媒体放在 `files` 下、把分数放在 `stats` 下，标签是扁平数组。
  /// 在仓库层转回 Freezed 模型需要的旧字段形状，界面层不用感知两种响应。
  Map<String, dynamic> _normalizeNewPost(Map<String, dynamic> post) {
    final files = post['files'] as Map;
    final meta = files['meta'] is Map ? files['meta'] as Map : const {};
    final original = files['original'] is Map
        ? files['original'] as Map
        : const {};
    final preview = files['preview'] is Map
        ? files['preview'] as Map
        : const {};
    final sample = files['sample'] is Map ? files['sample'] as Map : null;
    final stats = post['stats'] is Map ? post['stats'] as Map : const {};
    final score = stats['score'] is Map ? stats['score'] as Map : const {};
    final flags = post['flags'] is Map ? post['flags'] as Map : const {};
    final tags = post['tags'];

    final alternates = <String, dynamic>{};
    final video = files['video'];
    if (video is Map) {
      void addGroup(dynamic group) {
        if (group is! Map) return;
        for (final entry in group.entries) {
          final value = entry.value;
          if (value is Map && value['url'] is String) {
            alternates[entry.key.toString()] = {
              'urls': [value['url']],
            };
          }
        }
      }

      addGroup(video['samples']);
      addGroup(video['variants']);
    }

    final samplePayload = sample == null && alternates.isEmpty
        ? null
        : <String, dynamic>{
            'has': sample != null,
            'width': sample?['width'] ?? 0,
            'height': sample?['height'] ?? 0,
            'url': sample?['jpg'] ?? sample?['webp'],
            if (alternates.isNotEmpty) 'alternates': alternates,
          };

    return <String, dynamic>{
      'id': post['id'],
      'created_at': post['created_at'],
      'file': <String, dynamic>{
        'width': original['width'] ?? 0,
        'height': original['height'] ?? 0,
        'ext': meta['ext'] ?? 'bin',
        'size': meta['size'] ?? 0,
        'md5': meta['md5'] ?? '',
        'url': original['url'],
      },
      'preview': <String, dynamic>{
        'width': preview['width'] ?? 0,
        'height': preview['height'] ?? 0,
        'url': preview['jpg'] ?? preview['webp'],
      },
      'sample': samplePayload,
      'score': <String, dynamic>{
        'up': score['up'] ?? 0,
        'down': score['down'] ?? 0,
        'total': score['total'] ?? 0,
      },
      'tags': <String, dynamic>{
        'general': tags is List
            ? tags.whereType<String>().toList()
            : const <String>[],
      },
      'rating': post['rating'] ?? 's',
      'fav_count': stats['fav_count'] ?? 0,
      'description': post['description'] ?? '',
      'sources': post['sources'] is List
          ? (post['sources'] as List).whereType<String>().toList()
          : const <String>[],
      'approver_id': post['approver_id'],
      'flags': <String, dynamic>{
        'pending': flags['pending'] ?? false,
        'flagged': flags['flagged'] ?? false,
        'deleted': flags['deleted'] ?? false,
      },
    };
  }

  Future<List<E621Post>> getPosts({
    required String tags,
    int page = 1,
    int limit = 75,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get(
        '/posts.json',
        queryParameters: {'tags': tags, 'page': page, 'limit': limit},
        cancelToken: cancelToken,
      );

      return _parsePosts(response.data);
    } catch (e) {
      log('Error fetching posts: $e');
      rethrow;
    }
  }

  /// Fetches the total post count by scraping HTML pagination metadata.
  /// e621's JSON API does not expose total counts.
  ///
  /// Strategy:
  /// 1. Request `/posts?tags=xxx` WITHOUT a limit param, so e621 uses its
  ///    server-side default per-page (found in `data-user-per-page` on `<body>`).
  /// 2. Extract `data-total` (total pages at that per-page) from the `<nav>`.
  /// 3. Extract `data-user-per-page` from the `<body>`.
  /// 4. Return totalPages * perPage = approximate total post count.
  ///
  /// 返回 0 表示拿不到总数，调用方据此退化成「不显示总页数」。
  Future<int> fetchTotalPostCount({
    required String tags,
    CancelToken? cancelToken,
  }) async {
    // Web 上这个请求注定失败：e621 给 JSON API 配了 CORS 头，但 HTML 页面没有，
    // 浏览器会在拿到响应前就拦掉。既然结果必然是 0，就别发这个请求——它除了
    // 在日志里堆一条红色失败记录、误导排查之外没有任何作用。
    if (kIsWeb) return 0;

    try {
      final response = await _dio.get(
        '/posts',
        queryParameters: {'tags': tags},
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );

      final html = response.data.toString();

      // Extract data-total="X" from the pagination nav
      final totalMatch = RegExp(r'data-total="(\d+)"').firstMatch(html);
      // Extract data-user-per-page="X" from the <body> tag
      final perPageMatch = RegExp(
        r'data-user-per-page="(\d+)"',
      ).firstMatch(html);

      if (totalMatch != null && perPageMatch != null) {
        final totalPages = int.parse(totalMatch.group(1)!);
        final perPage = int.parse(perPageMatch.group(1)!);
        return totalPages * perPage;
      }
      return 0;
    } catch (e) {
      log('Error fetching total post count from HTML: $e');
      return 0;
    }
  }

  /// 热门榜单（E2）。scale = day / week / month。
  Future<List<E621Post>> getPopular({String scale = 'day'}) async {
    try {
      final response = await _dio.get(
        '/popular.json',
        queryParameters: {'scale': scale},
      );
      return _parsePosts(response.data);
    } catch (e) {
      log('Error fetching popular posts: $e');
      rethrow;
    }
  }
}
