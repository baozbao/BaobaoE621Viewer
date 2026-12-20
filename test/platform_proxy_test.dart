import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_e621_viewer/core/network/platform_proxy_io.dart';

void main() {
  test(
    'missing or invalid Android proxy leaves the default client unchanged',
    () {
      for (final data in [
        null,
        <String, dynamic>{},
        {'host': '', 'port': 8080},
        {'host': 'localhost', 'port': -1},
        {'host': 'localhost', 'port': 65536},
      ]) {
        expect(AndroidProxyOverrides.fromMap(data), isNull);
      }
    },
  );

  test(
    'HTTP and HTTPS use the Android proxy, exclusions retain their glob semantics',
    () {
      final proxy = AndroidProxyOverrides.fromMap({
        'host': '127.0.0.1',
        'port': 8080,
        'exclusionList': ['localhost', '*.example.local'],
      })!;
      expect(
        proxy.findProxy(Uri.parse('https://e621.net/posts.json')),
        'PROXY 127.0.0.1:8080',
      );
      expect(
        proxy.findProxy(Uri.parse('http://e926.net')),
        'PROXY 127.0.0.1:8080',
      );
      expect(proxy.findProxy(Uri.parse('http://localhost')), 'DIRECT');
      expect(proxy.findProxy(Uri.parse('http://api.EXAMPLE.local')), 'DIRECT');
      expect(
        proxy.findProxy(Uri.parse('http://notlocalhost')),
        'PROXY 127.0.0.1:8080',
      );
      expect(
        AndroidProxyOverrides.fromMap({
          'host': '::1',
          'port': 8080,
        })!.findProxy(Uri.parse('https://example.test')),
        'PROXY [::1]:8080',
      );
    },
  );

  test(
    'overrides send an actual HttpClient request through the selected proxy',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final request = server.first;
      final proxy = AndroidProxyOverrides.fromMap({
        'host': '127.0.0.1',
        'port': server.port,
      })!;
      final client = proxy.createHttpClient(null);
      addTearDown(() => client.close(force: true));
      final pending = client.getUrl(
        Uri.parse('http://does-not-resolve.invalid/probe'),
      );
      final outgoing = await pending;
      final response = outgoing.close();
      final incoming = await request;
      expect(incoming.uri.toString(), 'http://does-not-resolve.invalid/probe');
      incoming.response.write('proxied');
      await incoming.response.close();
      final result = await response;
      expect(result.statusCode, 200);
      await result.drain<void>();
    },
  );
}
