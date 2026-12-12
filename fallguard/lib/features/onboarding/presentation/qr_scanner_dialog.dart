import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../app/theme.dart';

/// Kết quả trích xuất từ mã QR cấu hình thiết bị
class QrConfigResult {
  final String deviceId;
  final String pairingCode;
  final String serverUrl;
  final String? apiKey;

  const QrConfigResult({
    required this.deviceId,
    required this.pairingCode,
    required this.serverUrl,
    this.apiKey,
  });

  /// Parse từ JSON, URL scheme hoặc đường dẫn HTTP/HTTPS trực tiếp
  static QrConfigResult? parse(String rawData) {
    try {
      final trimmed = rawData.trim();
      // Trường hợp 1: Chuỗi JSON cấu hình
      if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
        final map = json.decode(trimmed) as Map<String, dynamic>;
        final devId = (map['device_id'] ?? map['deviceId'] ?? 'home_canh_bao_te_nga_01').toString().trim();
        final srvUrl = (map['server_url'] ?? map['serverUrl'] ?? '').toString().trim();
        if (devId.isEmpty && srvUrl.isEmpty) return null;
        return QrConfigResult(
          deviceId: devId.isEmpty ? 'home_canh_bao_te_nga_01' : devId,
          pairingCode: (map['pairing_code'] ?? map['pairingCode'] ?? '123456').toString(),
          serverUrl: srvUrl.isEmpty ? 'http://127.0.0.1:5000' : srvUrl,
          apiKey: map['api_key']?.toString() ?? map['apiKey']?.toString(),
        );
      }

      // Trường hợp 2: URI scheme: fallguard://connect?device_id=...&server_url=...
      if (trimmed.startsWith('fallguard://') || trimmed.startsWith('canhbaotenga://')) {
        final uri = Uri.parse(trimmed);
        final devId = uri.queryParameters['device_id'] ?? uri.queryParameters['deviceId'] ?? 'home_canh_bao_te_nga_01';
        return QrConfigResult(
          deviceId: devId.trim(),
          pairingCode: uri.queryParameters['pairing_code'] ?? '123456',
          serverUrl: uri.queryParameters['server_url'] ?? 'http://127.0.0.1:5000',
          apiKey: uri.queryParameters['api_key'],
        );
      }

      // Trường hợp 3: QR chứa trực tiếp link API Server (http:// hoặc https://)
      if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
        return QrConfigResult(
          deviceId: 'home_canh_bao_te_nga_01',
          pairingCode: '123456',
          serverUrl: trimmed,
        );
      }
    } catch (e) {
      debugPrint('[QrScanner] Lỗi parse QR: $e');
    }
    return null;
  }
}

/// Màn hình toàn màn hình Quét mã QR cấu hình hệ thống bằng Camera
class QrScannerDialog extends StatefulWidget {
  const QrScannerDialog({super.key});

  @override
  State<QrScannerDialog> createState() => _QrScannerDialogState();
}

class _QrScannerDialogState extends State<QrScannerDialog>
    with WidgetsBindingObserver {
  late final MobileScannerController _controller;
  bool _hasScanned = false;
  String? _scanErrorMessage;
  DateTime? _lastErrorTime;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = MobileScannerController(
      autoStart: false,
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
      torchEnabled: false,
      formats: const [BarcodeFormat.qrCode],
    );
    // Đợi màn hình chuyển trang xong mới khởi động CameraX tránh lỗi genericError trên Android/MIUI
    Future.delayed(const Duration(milliseconds: 250), () {
      if (mounted && !_hasScanned) {
        _startCamera();
      }
    });
  }

  Future<void> _startCamera() async {
    try {
      await _controller.start();
    } catch (_) {
      // MobileScanner errorBuilder sẽ hiển thị chi tiết nếu không mở được camera
    }
  }

  Future<void> _retryCamera() async {
    try {
      await _controller.stop();
    } catch (_) {}
    await Future.delayed(const Duration(milliseconds: 200));
    if (mounted) {
      await _startCamera();
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isEmpty) {
      _triggerScanError('Bộ nhớ tạm đang trống. Hãy sao chép link API hoặc JSON cấu hình trước.');
      return;
    }
    final result = QrConfigResult.parse(raw);
    if (result != null && mounted) {
      _hasScanned = true;
      await _controller.stop();
      if (mounted) Navigator.of(context).pop(result);
    } else {
      _triggerScanError('Nội dung bộ nhớ tạm không phải link API hoặc JSON hợp lệ.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.isInitialized) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _controller.start();
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        _controller.stop();
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_hasScanned) return;
    final barcodes = capture.barcodes;
    for (final barcode in barcodes) {
      final rawValue = barcode.rawValue;
      if (rawValue != null && rawValue.isNotEmpty) {
        final result = QrConfigResult.parse(rawValue);
        if (result != null) {
          _hasScanned = true;
          _controller.stop();
          Navigator.of(context).pop(result);
          break;
        } else {
          _triggerScanError('Mã QR không đúng định dạng thiết bị hoặc URL: "$rawValue"');
          break;
        }
      }
    }
  }

  void _triggerScanError(String message) {
    final now = DateTime.now();
    if (_lastErrorTime != null && now.difference(_lastErrorTime!).inSeconds < 2) {
      return;
    }
    _lastErrorTime = now;
    if (mounted) {
      setState(() => _scanErrorMessage = message);
    }
  }

  void _useSampleQr() {
    const sample = QrConfigResult(
      deviceId: 'home_canh_bao_te_nga_01',
      pairingCode: '123456',
      serverUrl: 'http://127.0.0.1:5000',
    );
    Navigator.of(context).pop(sample);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
          backgroundColor: AppColors.navy,
          foregroundColor: Colors.white,
          title: const Text('Quét mã QR thiết bị'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.cameraswitch_rounded),
              tooltip: 'Đổi camera trước / sau',
              onPressed: () => _controller.switchCamera(),
            ),
            IconButton(
              icon: const Icon(Icons.flash_on_rounded),
              tooltip: 'Bật/Tắt đèn Flash',
              onPressed: () => _controller.toggleTorch(),
            ),
          ],
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error, child) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.videocam_off_rounded, color: AppColors.danger, size: 52),
                        const SizedBox(height: 12),
                        const Text(
                          'Không thể khởi động camera quét QR',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Mã lỗi: ${error.errorCode.name}. Hãy đảm bảo không có ứng dụng nào khác đang dùng camera rồi thử lại.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _retryCamera,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Thử bật lại camera'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            // Khung ngắm quét mã ở giữa màn hình
            Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.cyan, width: 3),
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),

            // Hướng dẫn & lỗi phía dưới
            Positioned(
              left: 20,
              right: 20,
              bottom: 28,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_scanErrorMessage != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _scanErrorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Đưa mã QR (JSON cấu hình hoặc link API http://...) vào giữa khung xanh',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pasteFromClipboard,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                        ),
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        label: const Text('Dán link từ bộ nhớ tạm'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _useSampleQr,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.cyan,
                          side: const BorderSide(color: AppColors.cyan),
                        ),
                        icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                        label: const Text('Điền nhanh cấu hình mẫu'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
    );
  }
}
