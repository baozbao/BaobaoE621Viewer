import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';

class MediaPlayer extends StatefulWidget {
  final String videoUrl;
  final bool autoPlay;
  final bool active;
  final bool looping;
  final double aspectRatio;

  const MediaPlayer({
    super.key,
    required this.videoUrl,
    this.autoPlay = true,
    this.active = true,
    this.looping = true,
    required this.aspectRatio,
  });

  @override
  State<MediaPlayer> createState() => _MediaPlayerState();
}

class _MediaPlayerState extends State<MediaPlayer> {
  VideoPlayerController? _videoPlayerController;
  ChewieController? _chewieController;
  bool _hasError = false;
  String _errorMessage = '';
  int _initGeneration = 0;
  bool _pausedForInactive = false;
  bool _autoPlayPending = false;

  @override
  void initState() {
    super.initState();
    _autoPlayPending = widget.autoPlay;
    _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    final generation = ++_initGeneration;
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.videoUrl),
      httpHeaders: const {'User-Agent': 'E621Mobile/1.0 (by Baozbao)'},
    );
    _videoPlayerController = controller;

    try {
      // 初始化限时 30 秒：网络不通/解码器打不开时不再无限转圈，
      // 而是走到错误分支给出提示（原实现会永远停在 loading）。
      await controller.initialize().timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw Exception('视频加载超时，请检查网络后重试'),
      );
      if (!mounted || generation != _initGeneration) return;

      if (widget.active && widget.autoPlay) _autoPlayPending = false;
      _chewieController = ChewieController(
        videoPlayerController: controller,
        autoPlay: widget.autoPlay && widget.active,
        looping: widget.looping,
        aspectRatio: widget.aspectRatio,
        allowFullScreen: true,
        allowMuting: true,
        showControls: true,
        showOptions: false,
        errorBuilder: (context, errorMessage) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error, color: Colors.redAccent, size: 40),
                const SizedBox(height: 8),
                Text(
                  errorMessage,
                  style: const TextStyle(color: Colors.white),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          );
        },
      );

      if (mounted) {
        setState(() {});
      }
    } catch (e) {
      if (!mounted || generation != _initGeneration) return;
      setState(() {
        _hasError = true;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  void didUpdateWidget(covariant MediaPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl) {
      _releasePlayer();
      _pausedForInactive = false;
      _autoPlayPending = widget.autoPlay;
      _hasError = false;
      _errorMessage = '';
      _initializePlayer();
      return;
    }
    final controller = _chewieController?.videoPlayerController;
    if (oldWidget.active && !widget.active) {
      if (controller != null && controller.value.isPlaying) {
        _pausedForInactive = true;
        controller.pause();
      }
    } else if (!oldWidget.active && widget.active) {
      final shouldPlay = _pausedForInactive || _autoPlayPending;
      _pausedForInactive = false;
      if (shouldPlay) {
        _autoPlayPending = false;
        controller?.play();
      }
    }
  }

  void _releasePlayer() {
    _initGeneration++;
    final video = _videoPlayerController;
    final chewie = _chewieController;
    _videoPlayerController = null;
    _chewieController = null;
    video?.dispose();
    chewie?.dispose();
  }

  @override
  void dispose() {
    _releasePlayer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return Container(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error, color: Colors.redAccent, size: 40),
              const SizedBox(height: 8),
              Text(
                '播放失败\n$_errorMessage',
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (_chewieController != null &&
        _chewieController!.videoPlayerController.value.isInitialized) {
      return Container(
        color: Colors.black,
        child: Chewie(controller: _chewieController!),
      );
    } else {
      return Container(
        color: Colors.black,
        child: const Center(child: CircularProgressIndicator()),
      );
    }
  }
}
