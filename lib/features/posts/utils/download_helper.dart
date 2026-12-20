import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/e621_post.dart';
import '../../../core/network/api_client.dart';
import '../../../core/constants/strings.dart';
import '../../../core/utils/error_messages.dart';
import '../../../core/utils/post_format.dart';
import '../../download/services/download_ops_io.dart'
    if (dart.library.js_interop) '../../download/services/download_ops_web.dart'
    as download_ops;

/// 下载工具（B5）：走全局 [dioProvider]（带 UA / 日志拦截器），
/// 带进度反馈、画质选择、完成/失败提示。
class DownloadHelper {
  const DownloadHelper._();

  /// 弹出画质选择底部弹层：原图 / 采样图（带各自体积）。
  static void showDownloadSheet(
    BuildContext context,
    WidgetRef ref,
    E621Post post,
  ) {
    if (post.file.url == null) return;

    final originalUrl = post.file.url!;
    final sample = post.sample;
    final rawSampleUrl = sample?.url;
    final sampleUrl =
        rawSampleUrl != null &&
            rawSampleUrl.isNotEmpty &&
            rawSampleUrl != originalUrl
        ? rawSampleUrl
        : null;

    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                Strings.downloadChooseQuality,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.high_quality),
              title: const Text(Strings.downloadOriginal),
              subtitle: Text(
                '${post.file.ext.toUpperCase()} · ${PostFormat.fileSize(post.file.size)}',
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _startDownload(
                  context,
                  ref,
                  originalUrl,
                  '${post.id}.${post.file.ext}',
                );
              },
            ),
            if (sampleUrl != null)
              ListTile(
                leading: const Icon(Icons.image),
                title: const Text(Strings.downloadSample),
                subtitle: Text(
                  '${sample?.width ?? post.preview.width}x${sample?.height ?? post.preview.height}',
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  // 采样图恒为静态图，即使原帖是视频也一样。
                  _startDownload(
                    context,
                    ref,
                    sampleUrl,
                    '${post.id}_sample.${_extensionFromUrl(sampleUrl)}',
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  static Future<void> _startDownload(
    BuildContext context,
    WidgetRef ref,
    String url,
    String filename,
  ) async {
    final messenger = ScaffoldMessenger.of(context);

    if (kIsWeb) {
      _snack(messenger, Strings.downloadWebDisabled);
      return;
    }

    // WidgetRef 不跨 await 使用，用户离开详情页后仍可安全完成已开始的保存。
    final dio = ref.read(dioProvider);
    final progress = ValueNotifier<double>(0);
    var showedProgress = false;
    String? message;
    try {
      if (!await download_ops.ensureAccess()) {
        message = Strings.permissionDenied;
      } else if (messenger.mounted) {
        // 进度用一个可刷新的 SnackBar 表达。
        messenger.clearSnackBars();
        showedProgress = true;
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(minutes: 5),
            content: ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (context, value, child) => Row(
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      value: value > 0 ? value : null,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    '${Strings.downloading} ${(value * 100).toStringAsFixed(0)}%',
                  ),
                ],
              ),
            ),
          ),
        );

        await download_ops.downloadOne(
          dio,
          url,
          filename,
          null,
          onReceiveProgress: (received, total) {
            if (total > 0) progress.value = received / total;
          },
        );
        message = Strings.downloadSaved;
      }
    } catch (e) {
      message = '${Strings.downloadFailed}: ${humanizeError(e)}';
    } finally {
      if (showedProgress && messenger.mounted) {
        // 进度可能尚在队列中或已被划走，不能假定其 controller 仍是队首。
        messenger.clearSnackBars();
      }
      // 传输已结束，不再写入 notifier；移除界面时不能等待 SnackBar 动画的 Future。
      progress.dispose();
    }
    if (message != null) _snack(messenger, message);
  }

  static void _snack(ScaffoldMessengerState messenger, String msg) {
    if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(msg)));
  }

  static String _extensionFromUrl(String url, {String fallback = 'jpg'}) {
    final path = Uri.tryParse(url)?.path ?? '';
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return fallback;
    return name.substring(dot + 1).toLowerCase();
  }
}
