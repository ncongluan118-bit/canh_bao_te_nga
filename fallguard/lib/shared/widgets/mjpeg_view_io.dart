import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

/// Hiển thị luồng MJPEG (/video_feed) trên Android / Desktop bằng Dio stream
class MjpegView extends StatefulWidget {
  final String streamUrl;
  final BoxFit fit;

  const MjpegView({
    super.key,
    required this.streamUrl,
    this.fit = BoxFit.contain,
  });

  @override
  State<MjpegView> createState() => _MjpegViewState();
}

class _MjpegViewState extends State<MjpegView> {
  CancelToken? _cancelToken;
  StreamSubscription<List<int>>? _sub;
  Uint8List? _currentFrame;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _startStream();
  }

  @override
  void didUpdateWidget(covariant MjpegView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamUrl != widget.streamUrl) {
      _stopStream();
      _startStream();
    }
  }

  @override
  void dispose() {
    _stopStream();
    super.dispose();
  }

  void _stopStream() {
    _cancelToken?.cancel();
    _sub?.cancel();
    _cancelToken = null;
    _sub = null;
  }

  Future<void> _startStream() async {
    if (widget.streamUrl.isEmpty) return;
    setState(() {
      _hasError = false;
      _currentFrame = null;
    });

    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    try {
      final dio = Dio();
      final response = await dio.get<ResponseBody>(
        widget.streamUrl,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: Duration.zero,
        ),
      );

      final buffer = <int>[];
      int? startIdx;

      _sub = response.data?.stream.listen(
        (chunk) {
          buffer.addAll(chunk);
          while (true) {
            if (startIdx == null) {
              startIdx = _findMarker(buffer, 0xFF, 0xD8, 0);
              if (startIdx == null) {
                if (buffer.length > 2) {
                  buffer.removeRange(0, buffer.length - 1);
                }
                break;
              }
            }
            final endIdx = _findMarker(buffer, 0xFF, 0xD9, startIdx! + 2);
            if (endIdx == null) break;

            final frame = Uint8List.fromList(
              buffer.sublist(startIdx!, endIdx + 2),
            );
            buffer.removeRange(0, endIdx + 2);
            startIdx = null;

            if (mounted) {
              setState(() {
                _currentFrame = frame;
                _hasError = false;
              });
            }
          }
        },
        onError: (_) {
          if (mounted) setState(() => _hasError = true);
        },
        onDone: () {
          if (mounted && _currentFrame == null) {
            setState(() => _hasError = true);
          }
        },
        cancelOnError: true,
      );
    } catch (_) {
      if (mounted && !cancelToken.isCancelled) {
        setState(() => _hasError = true);
      }
    }
  }

  int? _findMarker(List<int> data, int b1, int b2, int from) {
    for (int i = from; i < data.length - 1; i++) {
      if (data[i] == b1 && data[i + 1] == b2) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.streamUrl.isEmpty) {
      return const Center(
        child: Text(
          'Chưa có địa chỉ luồng camera',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
      );
    }

    if (_currentFrame != null) {
      return Image.memory(
        _currentFrame!,
        fit: widget.fit,
        gaplessPlayback: true,
      );
    }

    if (_hasError) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.videocam_off_rounded, color: Colors.redAccent, size: 32),
            SizedBox(height: 6),
            Text(
              'Không tải được luồng video từ máy chủ AI',
              style: TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      );
    }

    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white70),
          SizedBox(height: 8),
          Text(
            'Đang kết nối luồng camera...',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
