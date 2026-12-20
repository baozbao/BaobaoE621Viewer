import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_e621_viewer/core/utils/error_messages.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';
import 'package:flutter_e621_viewer/features/posts/repositories/post_repository.dart';

Dio _dioReturning(dynamic data) {
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.resolve(
          Response<dynamic>(
            requestOptions: options,
            statusCode: 200,
            data: data,
          ),
        );
      },
    ),
  );
  return dio;
}

Map<String, dynamic> _newPost({bool video = false}) {
  final files = <String, dynamic>{
    'meta': {'md5': 'abc', 'ext': video ? 'webm' : 'webp', 'size': 1234},
    'original': {
      'width': 100,
      'height': 50,
      'url': 'https://static.test/original.${video ? 'webm' : 'webp'}',
    },
    'preview': {
      'width': 10,
      'height': 5,
      'jpg': 'https://static.test/preview.jpg',
      'webp': 'https://static.test/preview.webp',
    },
    'sample': {
      'width': 20,
      'height': 10,
      'jpg': 'https://static.test/sample.jpg',
      'webp': 'https://static.test/sample.webp',
    },
  };
  if (video) {
    files['video'] = {
      'has': true,
      'samples': {
        '720p': {'url': 'https://static.test/sample_720p.mp4'},
        '480p': {'url': 'https://static.test/sample_480p.mp4'},
      },
      'variants': {
        'mp4': {'url': 'https://static.test/alternate.mp4'},
      },
    };
  }
  return {
    'id': 42,
    'created_at': '2026-01-01T00:00:00Z',
    'files': files,
    'stats': {
      'score': {'up': 5, 'down': -1, 'total': 4},
      'fav_count': 7,
    },
    'tags': ['cat', 'female'],
    'rating': 's',
    'description': 'desc',
    'sources': ['https://source.test/image'],
    'approver_id': null,
    'flags': {'pending': false, 'flagged': false, 'deleted': false},
  };
}

void main() {
  test(
    'getPosts rejects HTTP 200 payloads that are not a valid post list',
    () async {
      for (final data in <dynamic>[
        {'success': false},
        {'posts': 'not-a-list'},
        {
          'posts': [<String, dynamic>{}],
        },
        '<html>not json</html>',
        null,
      ]) {
        final dio = _dioReturning(data);
        addTearDown(dio.close);
        await expectLater(
          PostRepository(dio).getPosts(tags: 'cat'),
          throwsA(isA<FormatException>()),
          reason: '$data',
        );
      }
    },
  );

  test('getPopular uses the same validation', () async {
    for (final data in [
      {'success': false},
      {
        'posts': [
          <String, dynamic>{'id': 1},
        ],
      },
    ]) {
      final dio = _dioReturning(data);
      addTearDown(dio.close);
      await expectLater(
        PostRepository(dio).getPopular(),
        throwsA(isA<FormatException>()),
      );
    }
  });

  test('a valid empty list is still a normal empty result', () async {
    final dio = _dioReturning({'posts': <dynamic>[]});
    addTearDown(dio.close);
    final repo = PostRepository(dio);
    expect(await repo.getPosts(tags: 'cat'), isEmpty);
    expect(await repo.getPopular(), isEmpty);
    expect(
      humanizeError(const FormatException('接口返回的数据格式异常，请稍后重试')),
      '接口返回的数据格式异常，请稍后重试',
    );
  });

  test(
    'getPosts accepts the current bare-array API shape and normalizes fields',
    () async {
      final dio = _dioReturning([_newPost()]);
      addTearDown(dio.close);
      final post = (await PostRepository(dio).getPosts(tags: 'cat')).single;

      expect(post.id, 42);
      expect(post.file.ext, 'webp');
      expect(post.file.width, 100);
      expect(post.file.url, 'https://static.test/original.webp');
      expect(post.preview.url, 'https://static.test/preview.jpg');
      expect(post.sample?.url, 'https://static.test/sample.jpg');
      expect(post.tags.general, ['cat', 'female']);
      expect(post.score.total, 4);
      expect(post.favCount, 7);
      expect(post.flags.deleted, isFalse);
    },
  );

  test(
    'getPopular accepts bare arrays and maps video transcode URLs',
    () async {
      final dio = _dioReturning([_newPost(video: true)]);
      addTearDown(dio.close);
      final post = (await PostRepository(dio).getPopular()).single;
      expect(post.file.ext, 'webm');
      expect(post.bestVideoUrl, 'https://static.test/sample_720p.mp4');
    },
  );
}
