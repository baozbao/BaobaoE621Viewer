import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_e621_viewer/features/download/services/batch_download_service.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';

E621Post _post(int id, {bool downloadable = true}) => E621Post(
  id: id,
  createdAt: '2026-01-01',
  file: PostFile(
    width: 1,
    height: 1,
    ext: 'jpg',
    size: 3,
    md5: 'test',
    url: downloadable ? 'https://example.test/$id.jpg' : null,
  ),
  preview: const PostPreview(width: 1, height: 1),
  score: const PostScore(up: 0, down: 0, total: 0),
  tags: const PostTags(),
  rating: 's',
  favCount: 0,
  flags: const PostFlags(pending: false, flagged: false, deleted: false),
);

void main() {
  test('部分失败与缺失地址只计失败，完成后明确通知终态', () async {
    final progress = BatchProgress();
    addTearDown(progress.dispose);
    var terminalNotifications = 0;
    progress.addListener(() {
      expect(
        progress.done + progress.failed,
        lessThanOrEqualTo(progress.total),
      );
      if (progress.isFinished) terminalNotifications++;
    });
    final requests = <String>[];
    final result = await BatchDownloadService.run(
      dio: Dio(),
      posts: [_post(1), _post(2), _post(3, downloadable: false)],
      webmToMp4: false,
      progress: progress,
      ensureAccess: () async => true,
      downloadOne:
          (dio, url, filename, album, {cancelToken, onReceiveProgress}) async {
            requests.add(filename);
            if (filename == '2.jpg') throw StateError('save failed');
          },
    );
    expect(requests, ['1.jpg', '2.jpg']);
    expect(result.done, 1);
    expect(result.failed, 2);
    expect(result.cancelled, isFalse);
    expect(result.succeededIds, {1});
    expect(progress.isFinished, isTrue);
    expect(terminalNotifications, 1);
  });

  test('拒绝权限不启动下载，也会进入终态', () async {
    final progress = BatchProgress();
    addTearDown(progress.dispose);
    final result = await BatchDownloadService.run(
      dio: Dio(),
      posts: [_post(1)],
      webmToMp4: false,
      progress: progress,
      ensureAccess: () async => false,
      downloadOne:
          (dio, url, filename, album, {cancelToken, onReceiveProgress}) async =>
              fail('permission denied must not download'),
    );
    expect(result.accessDenied, isTrue);
    expect(result.done, 0);
    expect(result.failed, 0);
    expect(result.succeededIds, isEmpty);
    expect(progress.isFinished, isTrue);
  });

  test('权限平台异常保留原因并通知终态', () async {
    final progress = BatchProgress();
    addTearDown(progress.dispose);
    final failure = StateError('platform unavailable');
    final result = await BatchDownloadService.run(
      dio: Dio(),
      posts: [_post(1)],
      webmToMp4: false,
      progress: progress,
      ensureAccess: () async => throw failure,
    );
    expect(result.error, same(failure));
    expect(progress.isFinished, isTrue);
  });

  test('取消令牌中断当前任务，清理结束前不提前结束，且不算失败', () async {
    final progress = BatchProgress();
    addTearDown(progress.dispose);
    final started = Completer<CancelToken>();
    final cleanedUp = Completer<void>();
    var requests = 0;
    final pending = BatchDownloadService.run(
      dio: Dio(),
      posts: [_post(1), _post(2)],
      webmToMp4: false,
      progress: progress,
      ensureAccess: () async => true,
      downloadOne:
          (dio, url, filename, album, {cancelToken, onReceiveProgress}) async {
            requests++;
            started.complete(cancelToken!);
            final error = await cancelToken.whenCancel;
            await cleanedUp.future;
            throw error;
          },
    );
    final token = await started.future;
    progress.cancel();
    expect(token.isCancelled, isTrue);
    expect(progress.isFinished, isFalse);
    cleanedUp.complete();
    final result = await pending;
    expect(requests, 1);
    expect(result.cancelled, isTrue);
    expect(result.done, 0);
    expect(result.failed, 0);
    expect(progress.isFinished, isTrue);
  });

  test('监听器销毁后取消活动任务，异步收尾不再通知已销毁对象', () async {
    final progress = BatchProgress();
    final started = Completer<CancelToken>();
    final pending = BatchDownloadService.run(
      dio: Dio(),
      posts: [_post(1)],
      webmToMp4: false,
      progress: progress,
      ensureAccess: () async => true,
      downloadOne:
          (dio, url, filename, album, {cancelToken, onReceiveProgress}) async {
            started.complete(cancelToken!);
            throw await cancelToken.whenCancel;
          },
    );
    final token = await started.future;
    progress.dispose();
    expect(token.isCancelled, isTrue);
    final result = await pending;
    expect(result.cancelled, isTrue);
  });

  test('相册保存已开始后取消，等待保存返回并保留实际成功计数', () async {
    final progress = BatchProgress();
    addTearDown(progress.dispose);
    final saving = Completer<void>();
    final saved = Completer<void>();
    final pending = BatchDownloadService.run(
      dio: Dio(),
      posts: [_post(1), _post(2)],
      webmToMp4: false,
      progress: progress,
      ensureAccess: () async => true,
      downloadOne:
          (dio, url, filename, album, {cancelToken, onReceiveProgress}) async {
            saving.complete();
            await saved.future;
          },
    );
    await saving.future;
    progress.cancel();
    expect(progress.isFinished, isFalse);
    saved.complete();
    final result = await pending;
    expect(result.done, 1);
    expect(result.failed, 0);
    expect(result.cancelled, isTrue);
    expect(result.succeededIds, {1});
  });
}