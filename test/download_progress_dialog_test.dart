import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_e621_viewer/core/constants/strings.dart';
import 'package:flutter_e621_viewer/features/download/services/batch_download_service.dart';
import 'package:flutter_e621_viewer/features/download/views/download_screen.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';

const _post = E621Post(
  id: 1,
  createdAt: '2026-01-01',
  file: PostFile(
    width: 1,
    height: 1,
    ext: 'jpg',
    size: 3,
    md5: 'test',
    url: 'https://example.test/1.jpg',
  ),
  preview: PostPreview(width: 1, height: 1),
  score: PostScore(up: 0, down: 0, total: 0),
  tags: PostTags(),
  rating: 's',
  favCount: 0,
  flags: PostFlags(pending: false, flagged: false, deleted: false),
);

Future<void> _openDialog(WidgetTester tester, BatchProgress progress) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => BatchDownloadProgressDialog(progress: progress),
            ),
            child: const Text('start'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('start'));
}

void main() {
  testWidgets('取消与系统返回都不会在当前任务收尾前关闭进度窗', (tester) async {
    final progress = BatchProgress();
    addTearDown(progress.dispose);
    await _openDialog(tester, progress);
    final started = Completer<void>();
    final cleanedUp = Completer<void>();
    final pending = BatchDownloadService.run(
      dio: Dio(),
      posts: [_post],
      webmToMp4: false,
      progress: progress,
      ensureAccess: () async => true,
      downloadOne:
          (dio, url, filename, album, {cancelToken, onReceiveProgress}) async {
            started.complete();
            final error = await cancelToken!.whenCancel;
            await cleanedUp.future;
            throw error;
          },
    );
    await tester.pumpAndSettle();
    await started.future;
    await tester.tap(find.text(Strings.cancel));
    await tester.pump();
    expect(find.text('正在取消…'), findsOneWidget);
    expect(find.byType(BatchDownloadProgressDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BatchDownloadProgressDialog), findsOneWidget);
    cleanedUp.complete();
    await pending;
    await tester.pumpAndSettle();
    expect(find.byType(BatchDownloadProgressDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('拒绝权限也会关闭进度窗，不依赖成功失败数量凑满', (tester) async {
    final progress = BatchProgress();
    addTearDown(progress.dispose);
    await _openDialog(tester, progress);
    final result = await BatchDownloadService.run(
      dio: Dio(),
      posts: [_post],
      webmToMp4: false,
      progress: progress,
      ensureAccess: () async => false,
    );
    await tester.pumpAndSettle();
    expect(result.accessDenied, isTrue);
    expect(progress.done + progress.failed, 0);
    expect(find.byType(BatchDownloadProgressDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('进度界面被移除时取消当前任务，收尾不访问已销毁界面', (tester) async {
    final progress = BatchProgress();
    addTearDown(progress.dispose);
    await _openDialog(tester, progress);
    final started = Completer<CancelToken>();
    final pending = BatchDownloadService.run(
      dio: Dio(),
      posts: [_post],
      webmToMp4: false,
      progress: progress,
      ensureAccess: () async => true,
      downloadOne:
          (dio, url, filename, album, {cancelToken, onReceiveProgress}) async {
            started.complete(cancelToken!);
            throw await cancelToken.whenCancel;
          },
    );
    await tester.pumpAndSettle();
    final token = await started.future;
    await tester.pumpWidget(const SizedBox.shrink());
    final result = await pending;
    expect(token.isCancelled, isTrue);
    expect(result.cancelled, isTrue);
    expect(tester.takeException(), isNull);
  });
}
