import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_e621_viewer/core/constants/strings.dart';
import 'package:flutter_e621_viewer/core/network/api_client.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';
import 'package:flutter_e621_viewer/features/posts/utils/download_helper.dart';

class _Adapter implements HttpClientAdapter {
  final started = Completer<void>();
  final respond = Completer<void>();
  int status = 200;
  Uri? requestedUri;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedUri = options.uri;
    started.complete();
    await respond.future;
    return ResponseBody.fromBytes(
      [1, 2, 3],
      status,
      headers: {
        Headers.contentLengthHeader: ['3'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _post = E621Post(
  id: 42,
  createdAt: '2026-01-01',
  file: PostFile(
    width: 1,
    height: 1,
    ext: 'jpg',
    size: 3,
    md5: 'test',
    url: 'https://example.test/42.jpg',
  ),
  preview: PostPreview(width: 1, height: 1),
  score: PostScore(up: 0, down: 0, total: 0),
  tags: PostTags(),
  rating: 's',
  favCount: 0,
  flags: PostFlags(pending: false, flagged: false, deleted: false),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final binaryMessenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  const galleryChannel = MethodChannel('gal');
  late Directory tempDir;
  late Dio dio;
  late _Adapter adapter;
  var saved = 0;
  String? savedPath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('e621-download-ui-test-');
    adapter = _Adapter();
    dio = Dio()..httpClientAdapter = adapter;
    saved = 0;
    savedPath = null;
    binaryMessenger.setMockMethodCallHandler(
      pathChannel,
      (call) async => tempDir.path,
    );
    binaryMessenger.setMockMethodCallHandler(galleryChannel, (call) async {
      if (call.method == 'hasAccess' || call.method == 'requestAccess') {
        return true;
      }
      if (call.method == 'putImage') {
        savedPath = (call.arguments as Map)['path'] as String?;
        saved++;
        return null;
      }
      throw MissingPluginException();
    });
  });

  tearDown(() async {
    dio.close(force: true);
    binaryMessenger.setMockMethodCallHandler(pathChannel, null);
    binaryMessenger.setMockMethodCallHandler(galleryChannel, null);
    for (final entity in await tempDir.list().toList()) {
      if (entity is Directory) {
        for (final file in await entity.list().toList()) {
          if (file is File) await file.delete();
        }
        await entity.delete();
      }
    }
    await tempDir.delete();
  });

  for (final scenario in [
    'queued success',
    'queued failure',
    'dismissed progress',
  ]) {
    testWidgets('single download snackbars finish safely: $scenario', (
      tester,
    ) async {
      final messengerKey = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dioProvider.overrideWithValue(dio)],
          child: MaterialApp(
            scaffoldMessengerKey: messengerKey,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () =>
                      DownloadHelper.showDownloadSheet(context, ref, _post),
                  child: const Text('download'),
                ),
              ),
            ),
          ),
        ),
      );
      if (scenario.startsWith('queued')) {
        messengerKey.currentState!.showSnackBar(
          const SnackBar(
            duration: Duration(minutes: 1),
            content: Text('earlier message'),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.tap(find.text('download'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text(Strings.downloadOriginal));
        await adapter.started.future.timeout(const Duration(seconds: 5));
      });
      await tester.pump(const Duration(milliseconds: 300));
      if (scenario == 'dismissed progress') {
        messengerKey.currentState!.removeCurrentSnackBar();
        messengerKey.currentState!.showSnackBar(
          const SnackBar(content: Text('another message')),
        );
      }
      adapter.status = scenario == 'queued failure' ? 404 : 200;
      adapter.respond.complete();
      final result = scenario == 'queued failure'
          ? find.textContaining(Strings.downloadFailed)
          : find.text(Strings.downloadSaved);
      for (
        var attempt = 0;
        attempt < 100 && result.evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }
      expect(result, findsOneWidget);
      expect(saved, scenario == 'queued failure' ? 0 : 1);
      expect(await tester.runAsync(() => tempDir.list().toList()), isEmpty);
      await tester.pump(const Duration(seconds: 6));
      expect(find.textContaining(Strings.downloading), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('sample download requests sample.url and keeps its extension', (
    tester,
  ) async {
    final post = _post.copyWith(
      preview: const PostPreview(
        width: 100,
        height: 80,
        url: 'https://example.test/preview-thumb.jpg',
      ),
      sample: const PostSample(
        has: true,
        width: 800,
        height: 600,
        url: 'https://example.test/42-sample.png?token=1',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () =>
                    DownloadHelper.showDownloadSheet(context, ref, post),
                child: const Text('download'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('download'));
    await tester.pumpAndSettle();
    expect(find.text(Strings.downloadSample), findsOneWidget);
    expect(find.text('800x600'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text(Strings.downloadSample));
      await adapter.started.future.timeout(const Duration(seconds: 5));
    });
    expect(
      adapter.requestedUri.toString(),
      'https://example.test/42-sample.png?token=1',
    );
    await tester.pump(const Duration(milliseconds: 300));
    adapter.respond.complete();
    for (var attempt = 0; attempt < 100 && saved == 0; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    }
    expect(saved, 1);
    expect(savedPath, endsWith('42_sample.png'));
    await tester.pump(const Duration(seconds: 6));
    await tester.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        if (await tempDir.list().isEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(await tester.runAsync(() => tempDir.list().toList()), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview thumbnail is not offered as a sample download', (
    tester,
  ) async {
    final post = _post.copyWith(
      preview: const PostPreview(
        width: 100,
        height: 80,
        url: 'https://example.test/preview-thumb.jpg',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dioProvider.overrideWithValue(dio)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () =>
                    DownloadHelper.showDownloadSheet(context, ref, post),
                child: const Text('download'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('download'));
    await tester.pumpAndSettle();
    expect(find.text(Strings.downloadOriginal), findsOneWidget);
    expect(find.text(Strings.downloadSample), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
