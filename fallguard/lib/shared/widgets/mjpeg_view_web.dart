// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

/// Hiển thị luồng MJPEG (/video_feed) trực tiếp trên trình duyệt Web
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
  static int _viewCounter = 0;
  late String _viewType;
  bool _hasError = false;
  bool _isLoaded = false;

  @override
  void initState() {
    super.initState();
    _registerView();
  }

  @override
  void didUpdateWidget(covariant MjpegView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamUrl != widget.streamUrl) {
      setState(() {
        _hasError = false;
        _isLoaded = false;
        _registerView();
      });
    }
  }

  void _registerView() {
    _viewCounter++;
    _viewType = 'mjpeg-view-$_viewCounter';
    final url = widget.streamUrl;
    final objectFit = switch (widget.fit) {
      BoxFit.cover => 'cover',
      BoxFit.fill => 'fill',
      _ => 'contain',
    };

    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final img = html.ImageElement()
        ..src = url
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = objectFit
        ..style.backgroundColor = '#000000'
        ..style.display = 'block';

      img.onLoad.listen((_) {
        if (mounted && !_isLoaded) {
          setState(() {
            _isLoaded = true;
            _hasError = false;
          });
        }
      });

      img.onError.listen((_) {
        if (mounted) {
          setState(() => _hasError = true);
        }
      });

      return img;
    });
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

    return Stack(
      fit: StackFit.expand,
      children: [
        HtmlElementView(key: ValueKey(_viewType), viewType: _viewType),
        if (!_isLoaded && !_hasError)
          const Center(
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
          ),
        if (_hasError)
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Column(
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
            ),
          ),
      ],
    );
  }
}
