import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_e621_viewer/features/posts/repositories/post_repository.dart';

void main() {
  test(
    'post JSON and count HTML requests receive the caller cancel token',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
      final received = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            received.add(options);
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: options.path == '/posts.json'
                    ? {'posts': <dynamic>[]}
                    : '<body data-user-per-page="20"><nav data-total="5"></nav></body>',
              ),
            );
          },
        ),
      );
      addTearDown(dio.close);
      final repo = PostRepository(dio);
      final token = CancelToken();
      await repo.getPosts(tags: 'cat', cancelToken: token);
      expect(
        await repo.fetchTotalPostCount(tags: 'cat', cancelToken: token),
        100,
      );
      expect(received.map((request) => request.path), [
        '/posts.json',
        '/posts',
      ]);
      expect(
        received.every((request) => identical(request.cancelToken, token)),
        isTrue,
      );
    },
  );

  test(
    'an already cancelled post request never reaches the transport',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
      var dispatched = false;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            dispatched = true;
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                data: {'posts': <dynamic>[]},
              ),
            );
          },
        ),
      );
      addTearDown(dio.close);
      final token = CancelToken()..cancel('replaced query');
      await expectLater(
        PostRepository(dio).getPosts(tags: 'cat', cancelToken: token),
        throwsA(
          isA<DioException>().having(
            (error) => error.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      expect(dispatched, isFalse);
    },
  );
}
