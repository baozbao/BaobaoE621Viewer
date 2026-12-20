import 'dart:io';
import 'package:dio/dio.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/network/api_client.dart';
import '../../../core/services/log_service.dart';
import 'download_cancellation.dart';

/// 移动端（Android/iOS）：批量存相册。

Future<bool> ensureAccess({bool toAlbum = false}) async {
  if (await Gal.hasAccess(toAlbum: toAlbum)) return true;
  return Gal.requestAccess(toAlbum: toAlbum);
}

bool _isVideo(String filename) {
  final lower = filename.toLowerCase();
  return lower.endsWith('.webm') || lower.endsWith('.mp4');
}

/// 下载单个文件到临时目录，再按类型写入相册指定 album，
/// 完成后清理临时文件。
Future<void> downloadOne(
  Dio dio,
  String url,
  String filename,
  String? album, {
  CancelToken? cancelToken,
  ProgressCallback? onReceiveProgress,
}) async {
  if (filename.isEmpty ||
      filename.contains(RegExp(r'[/\\]')) ||
      filename == '.' ||
      filename == '..') {
    throw ArgumentError.value(filename, 'filename', 'Expected a file name');
  }
  throwIfDownloadCancelled(cancelToken);
  final tempDir = await getTemporaryDirectory();
  // 每个任务独占目录，重复下载同一 post 不会互相覆盖或删除临时文件。
  final taskDir = await tempDir.createTemp('e621-download-');
  final savePath = '${taskDir.path}/$filename';

  try {
    await dio.download(
      url,
      savePath,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
      options: Options(extra: {AppLogInterceptor.typeKey: LogType.download}),
    );
    // 取消发生在字节下载完成与相册保存之间时，不再写入媒体库。
    throwIfDownloadCancelled(cancelToken);
    if (_isVideo(filename)) {
      await Gal.putVideo(savePath, album: album);
    } else {
      await Gal.putImage(savePath, album: album);
    }
  } finally {
    try {
      final file = File(savePath);
      if (await file.exists()) await file.delete();
      await taskDir.delete();
    } on FileSystemException {
      // 只清理本任务创建的目录，清理失败不覆盖原始下载/保存结果。
    }
  }
}
