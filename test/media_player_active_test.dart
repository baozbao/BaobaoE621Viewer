import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_e621_viewer/core/widgets/media_player.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _FakeVideoPlatform extends VideoPlayerPlatform {
  int _nextId = 1;
  final _events = <int, StreamController<VideoEvent>>{};
  final played = <int>[];
  final paused = <int>[];
  final uris = <int, String?>{};

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    final id = _nextId++;
    uris[id] = dataSource.uri;
    final events = StreamController<VideoEvent>();
    _events[id] = events;
    scheduleMicrotask(() {
      if (!events.isClosed) {
        events.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: const Duration(seconds: 1),
            size: const Size(100, 100),
          ),
        );
      }
    });
    return id;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) {
    return create(options.dataSource);
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    await _events[playerId]?.close();
  }

  @override
  Future<void> play(int playerId) async => played.add(playerId);

  @override
  Future<void> pause(int playerId) async => paused.add(playerId);

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Widget buildView(int playerId) => const SizedBox(key: ValueKey('fake-video'));

  @override
  Widget buildViewWithOptions(VideoViewOptions options) {
    return buildView(options.playerId);
  }
}

void main() {
  late VideoPlayerPlatform original;
  late _FakeVideoPlatform fake;

  setUp(() {
    original = VideoPlayerPlatform.instance;
    fake = _FakeVideoPlatform();
    VideoPlayerPlatform.instance = fake;
  });

  tearDown(() {
    VideoPlayerPlatform.instance = original;
  });

  Widget app({required bool active}) => MaterialApp(
    home: Scaffold(
      body: MediaPlayer(
        videoUrl: 'https://example.test/video.mp4',
        active: active,
        aspectRatio: 1,
      ),
    ),
  );

  testWidgets('inactive player stays paused until its page becomes active', (
    tester,
  ) async {
    await tester.pumpWidget(app(active: false));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    expect(fake.uris, isNotEmpty);
    expect(fake.played, isEmpty);

    await tester.pumpWidget(app(active: true));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    expect(fake.played, hasLength(1));

    await tester.pumpWidget(app(active: false));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    expect(fake.paused, isNotEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
