import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/services.dart';

const _proxyChannel = MethodChannel('flutter_e621_viewer/proxy');

Future<void> configurePlatformProxy() async {
  if (!Platform.isAndroid) return;
  try {
    final data = await _proxyChannel.invokeMapMethod<String, dynamic>(
      'getProxy',
    );
    final proxy = AndroidProxyOverrides.fromMap(data);
    if (proxy != null) HttpOverrides.global = proxy;
  } on PlatformException catch (error, stack) {
    developer.log('读取 Android 系统代理失败', error: error, stackTrace: stack);
  } on MissingPluginException catch (error, stack) {
    developer.log('Android 系统代理通道未就绪', error: error, stackTrace: stack);
  }
}

/// Dio、图片缓存和下载均通过 dart:io 创建客户端，统一沿用 Android 代理。
// shortcut: read at startup; restart after proxy changes, add resume refresh if live switching is needed.
class AndroidProxyOverrides extends HttpOverrides {
  AndroidProxyOverrides._(this._address, this._exclusions);

  final String _address;
  final List<RegExp> _exclusions;

  static AndroidProxyOverrides? fromMap(Map<String, dynamic>? data) {
    final host = data?['host'];
    final port = data?['port'];
    if (host is! String ||
        host.trim().isEmpty ||
        port is! int ||
        port < 1 ||
        port > 65535) {
      return null;
    }
    final address = Uri(host: host, port: port).authority;
    final exclusions = (data?['exclusionList'] as List? ?? const [])
        .whereType<String>()
        .where((pattern) => pattern.trim().isNotEmpty)
        .map(
          (pattern) => RegExp(
            '^${pattern.trim().split('*').map(RegExp.escape).join('.*')}\$',
            caseSensitive: false,
          ),
        )
        .toList();
    return AndroidProxyOverrides._(address, exclusions);
  }

  String findProxy(Uri uri) =>
      _exclusions.any((pattern) => pattern.hasMatch(uri.host))
      ? 'DIRECT'
      : 'PROXY $_address';

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = findProxy;
}
