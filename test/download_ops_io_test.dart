import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gal/gal.dart';
import 'package:flutter_e621_viewer/features/download/services/download_ops_io.dart'
    as ops;

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);

  final Future<ResponseBody> Function(RequestOptions, Future<void>?) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => respond(options, cancelFuture);

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  const galleryChannel = MethodChannel('gal');
  late Directory testDir;
  late Dio dio;
  late File unrelatedFile;
  final savedMethods = <String>[];
  final permissionRequests = <bool>[];
  var galleryFails = false;

  setUp(() async {
    testDir = await Directory.systemTemp.createTemp('e621-download-test-');
    unrelatedFile = await File(
      '${testDir.path}/keep.jpg',
    ).writeAsBytes([9, 8, 7]);
    savedMethods.clear();
    permissionRequests.clear();
    galleryFails = false;
    messenger.setMockMethodCallHandler(pathChannel, (call) async {
      if (call.method == 'getTemporaryDirectory') return testDir.path;
      throw MissingPluginException();
    });
    messenger.setMockMethodCallHandler(galleryChannel, (call) async {
      if (call.method == 'hasAccess' || call.method == 'requestAccess') {
        permissionRequests.add((call.arguments as Map)['toAlbum'] as bool);
        return true;
      }
      if (call.method == 'putImage' || call.method == 'putVideo') {
        final path = (call.arguments as Map)['path'] as String;
        expect(await File(path).readAsBytes(), [1, 2, 3]);
        savedMethods.add(call.method);
        if (galleryFails) throw PlatformException(code: 'NOT_ENOUGH_SPACE');
        return null;
      }
      throw MissingPluginException();
    });
    dio = Dio()
      ..httpClientAdapter = _Adapter((options, cancelFuture) async {
        return ResponseBody.fromBytes(
          [1, 2, 3],
          200,
          headers: {
            Headers.contentLengthHeader: ['3'],
          },
        );
      });
  });

  tearDown(() async {
    dio.close(force: true);
    messenger.setMockMethodCallHandler(pathChannel, null);
    messenger.setMockMethodCallHandler(galleryChannel, null);
    // 测试只创建了一层任务目录，逐个删除已知文件，不递归删除计算路径。
    for (final entity in await testDir.list().toList()) {
      if (entity is Directory) {
        for (final file in await entity.list().toList()) {
          if (file is File) await file.delete();
        }
        await entity.delete();
      } else if (entity is File) {
        await entity.delete();
      }
    }
    await testDir.delete();
  });

  Future<void> expectClean() async {
    expect(
      await testDir.list().where((entry) => entry is Directory).toList(),
      isEmpty,
    );
    expect(await unrelatedFile.readAsBytes(), [9, 8, 7]);
  }

  test('保存指定相册时检查相册权限', () async {
    expect(await ops.ensureAccess(toAlbum: true), isTrue);
    expect(permissionRequests, [true]);
  });

  test('实际下载后按扩展名保存图片/视频，并清理独占临时目录', () async {
    await ops.downloadOne(dio, 'https://example.test/image', '1.jpg', 'test');
    await ops.downloadOne(dio, 'https://example.test/video', '2.MP4', 'test');
    expect(savedMethods, ['putImage', 'putVideo']);
    await expectClean();
  });

  test('相册写入失败仍清理已下载文件，保留原始异常', () async {
    galleryFails = true;
    await expectLater(
      ops.downloadOne(dio, 'https://example.test/image', '1.jpg', null),
      throwsA(
        isA<GalException>().having(
          (e) => e.type,
          'type',
          GalExceptionType.notEnoughSpace,
        ),
      ),
    );
    await expectClean();
  });

  test('令牌传到真实 Dio 请求，取消后不保存相册并清理', () async {
    final started = Completer<void>();
    dio.httpClientAdapter = _Adapter((options, cancelFuture) async {
      started.complete();
      expect(cancelFuture, isNotNull);
      await cancelFuture;
      throw DioException.requestCancelled(
        requestOptions: options,
        reason: 'test',
      );
    });
    final token = CancelToken();
    final pending = ops.downloadOne(
      dio,
      'https://example.test/video',
      '1.mp4',
      null,
      cancelToken: token,
    );
    await started.future;
    token.cancel('test');
    await expectLater(
      pending,
      throwsA(
        isA<DioException>().having(CancelToken.isCancel, 'cancelled', true),
      ),
    );
    expect(savedMethods, isEmpty);
    await expectClean();
  });

  test('收到最后一批字节时取消，也不会继续写入相册', () async {
    final token = CancelToken();
    await expectLater(
      ops.downloadOne(
        dio,
        'https://example.test/image',
        '1.jpg',
        null,
        cancelToken: token,
        onReceiveProgress: (received, total) {
          if (received == total) token.cancel('test');
        },
      ),
      throwsA(
        isA<DioException>().having(CancelToken.isCancel, 'cancelled', true),
      ),
    );
    expect(savedMethods, isEmpty);
    await expectClean();
  });

  test('拒绝带路径的文件名，不触碰已有文件', () async {
    await expectLater(
      ops.downloadOne(dio, 'https://example.test/image', '../keep.jpg', null),
      throwsArgumentError,
    );
    await expectClean();
  });
}
