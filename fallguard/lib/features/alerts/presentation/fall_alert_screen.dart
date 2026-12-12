import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../app/router.dart';
import '../../../app/theme.dart';
import '../../../core/network/server_config_service.dart';
import '../domain/alert_repository.dart';

/// Màn hình Cảnh báo Té ngã Khẩn cấp toàn diện cho Giai đoạn 2
class FallAlertScreen extends StatefulWidget {
  final String? alertId;

  const FallAlertScreen({super.key, this.alertId});

  @override
  State<FallAlertScreen> createState() => _FallAlertScreenState();
}

class _FallAlertScreenState extends State<FallAlertScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  AlertRepository get _alertRepo => ServerConfigService().alertRepository;

  int _countdownSeconds = 30;
  Timer? _countdownTimer;
  bool _isAutoCalling = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..repeat(reverse: true);

    _startCountdown();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_countdownSeconds > 0) {
        if (mounted) setState(() => _countdownSeconds--);
      } else {
        timer.cancel();
        _triggerAutoEmergencyCall();
      }
    });
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    if (mounted) {
      setState(() => _countdownSeconds = -1);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✅ Đã hủy đếm ngược tự động gọi điện.'),
          backgroundColor: AppColors.safe,
        ),
      );
    }
  }

  Future<void> _triggerAutoEmergencyCall() async {
    if (_isAutoCalling) return;
    _isAutoCalling = true;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🚨 Hết 30 giây! Đang tự động kết nối cuộc gọi khẩn cấp...'),
          backgroundColor: AppColors.danger,
          duration: Duration(seconds: 3),
        ),
      );
    }
    await _callNumber('0901234567');
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _callNumber(String phoneNumber) async {
    final uri = Uri.parse('tel:$phoneNumber');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Không thể mở ứng dụng gọi điện tới $phoneNumber.')),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đang mô phỏng cuộc gọi SOS tới: $phoneNumber')),
        );
      }
    }
  }

  Future<void> _handleAcknowledge({required bool falseAlarm}) async {
    _countdownTimer?.cancel();
    await _alertRepo.acknowledge(widget.alertId ?? 'fall_latest', falseAlarm: falseAlarm);
    if (mounted) {
      context.go(AppRoutes.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();

    return Scaffold(
      backgroundColor: AppColors.danger,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            children: [
              // Nút quay lại để người dùng tự do thao tác các phần khác trên app trong khi vẫn có cảnh báo
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      if (Navigator.of(context).canPop()) {
                        Navigator.of(context).pop();
                      } else {
                        context.go(AppRoutes.home);
                      }
                    },
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('Thu gọn / Tiếp tục dùng app', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
              // Thanh tiêu đề cảnh báo nhấp nháy
              AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) => Transform.scale(
                  scale: 1.0 + 0.1 * _pulseController.value,
                  child: child,
                ),
                child: const Icon(
                  Icons.warning_rounded,
                  size: 58,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'PHÁT HIỆN TÉ NGÃ KHẨN CẤP!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Ghi nhận: ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} - ${now.day}/${now.month}/${now.year}',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 12),

              // Đồng hồ đếm ngược SOS 30 giây
              if (_countdownSeconds >= 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Row(
                    children: [
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 38,
                            height: 38,
                            child: CircularProgressIndicator(
                              value: _countdownSeconds / 30.0,
                              strokeWidth: 3.5,
                              color: Colors.white,
                              backgroundColor: Colors.white24,
                            ),
                          ),
                          Text(
                            '$_countdownSeconds',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tự động gọi cấp cứu sau:',
                              style: TextStyle(color: Colors.white70, fontSize: 11),
                            ),
                            Text(
                              'Đang kích hoạt quy trình SOS',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: _cancelCountdown,
                        style: TextButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.2),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        child: const Text('Hủy đếm', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 12),

              // Khung ảnh hiện trường chụp bởi AI
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 2),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Giả lập ảnh chụp khoảnh khắc té ngã
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.accessibility_new_rounded, size: 54, color: AppColors.dangerLight.withValues(alpha: 0.8)),
                          const SizedBox(height: 8),
                          const Text(
                            'Ảnh chụp tức thời từ Camera AI',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Phát hiện tư thế: Nằm / Té ngã trên sàn nhà',
                            style: TextStyle(color: Colors.white70, fontSize: 11),
                          ),
                        ],
                      ),
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text('Độ tin cậy: 92.4%', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      Positioned(
                        bottom: 10,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.dangerDark,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text('YOLO26-Pose: TÉ NGÃ', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Nút gọi khẩn cấp
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.danger,
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _callNumber('0901234567'),
                      icon: const Icon(Icons.phone_in_talk_rounded, size: 20),
                      label: const Text('Gọi người nhà', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFB91C1C),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(46),
                        side: const BorderSide(color: Colors.white54),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => _callNumber('115'),
                      icon: const Icon(Icons.local_hospital_rounded, size: 20),
                      label: const Text('Cấp cứu 115', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Xem camera trực tiếp
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white),
                    minimumSize: const Size.fromHeight(42),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => context.go(AppRoutes.camera),
                  icon: const Icon(Icons.videocam_rounded, size: 18),
                  label: const Text('Xem Camera AI', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(height: 12),

              // Xác nhận xử lý hoặc báo nhầm
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Colors.white30),
                        minimumSize: const Size.fromHeight(42),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _handleAcknowledge(falseAlarm: true),
                      child: const Text('Báo nhầm'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.safe,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(42),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _handleAcknowledge(falseAlarm: false),
                      child: const Text('Đã an toàn / Xử lý xong', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
