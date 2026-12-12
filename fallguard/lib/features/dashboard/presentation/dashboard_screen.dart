import '../../node/presentation/node_status_card.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router.dart';
import '../../../app/theme.dart';
import '../../../core/network/server_config_service.dart';
import '../../../shared/widgets/loading_skeleton.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/status_banner.dart';
import '../../alerts/data/mock_alert_repository.dart';
import '../../alerts/domain/alert_repository.dart';
import '../../alerts/domain/models/alert_model.dart';
import '../data/mock_camera_repository.dart';
import '../domain/camera_repository.dart';
import '../domain/models/status_model.dart';

/// Tab Tổng quan (Dashboard)
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  CameraRepository get _cameraRepo => ServerConfigService().cameraRepository;
  AlertRepository get _alertRepo => ServerConfigService().alertRepository;

  StatusModel? _status;
  List<AlertModel> _recentAlerts = [];
  String? _error;
  bool _isLoading = true;
  Timer? _statusTimer;
  DateTime? _noPersonStartTime;
  bool _hasActiveFallAlert = false;

  @override
  void initState() {
    super.initState();
    ServerConfigService().loadFromPrefs().then((_) {
      if (!mounted) return;
      _fetchStatus();
      _fetchRecentAlerts();
      _initStreams();
      _startPolling();
    });
  }

  void _startPolling() {
    _statusTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) _fetchStatus();
    });
  }

  void _initStreams() {
    _alertRepo.watchNew().listen((alert) {
      if (mounted) {
        setState(() {
          _hasActiveFallAlert = true;
          if (_cameraRepo is MockCameraRepository) {
            (_cameraRepo as MockCameraRepository).triggerFall(true);
          }
        });
        _fetchStatus();
        _fetchRecentAlerts();
      }
    });
  }

  Future<void> _fetchStatus() async {
    try {
      final status = await _cameraRepo.getStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _error = null;
        _isLoading = false;

        if (status.fallCount > 0) {
          _hasActiveFallAlert = true;
        }

        if (status.personCount == 0) {
          _noPersonStartTime ??= DateTime.now();
        } else {
          _noPersonStartTime = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Lỗi kết nối camera/AI: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _fetchRecentAlerts() async {
    try {
      final list = await _alertRepo.list();
      if (mounted) {
        setState(() => _recentAlerts = list.take(3).toList());
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onLongPress: () {
            // Nhấn giữ tiêu đề/logo 3 giây để giả lập té ngã ở chế độ Demo
            if (_alertRepo is MockAlertRepository) {
              (_alertRepo as MockAlertRepository).simulateFall();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('⚠️ Đã kích hoạt [Giả lập té ngã]!'),
                  backgroundColor: AppColors.danger,
                ),
              );
            }
          },
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.health_and_safety_rounded, color: AppColors.cyan, size: 24),
              SizedBox(width: 8),
              Text('Cảnh báo té ngã', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Cài đặt',
            onPressed: () => context.push(AppRoutes.settings),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_hasActiveFallAlert || (_status?.fallCount ?? 0) > 0)
            FallAlertBanner(
              onTap: () {
                context.push(AppRoutes.fallAlert);
              },
            ),
          Expanded(
            child: _isLoading
                ? const SkeletonLoader(itemCount: 4)
                : _error != null && _status == null
                    ? ErrorView(message: _error!, onRetry: _fetchStatus)
                    : RefreshIndicator(
                        onRefresh: () async {
                          await _fetchStatus();
                          await _fetchRecentAlerts();
                        },
                        child: ListView(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          children: [
                            if (_status != null) _buildHeroStatusCard(_status!),
                            if (_status != null) _buildMetricsRow(_status!),
                            if (!ServerConfigService().isDemoMode)
                              const Padding(
                                padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
                                child: NodeStatusCard(),
                              ),
                            const SizedBox(height: 10),
                            _buildCameraPreviewCard(),
                            const SizedBox(height: 10),
                            _buildQuickActions(),
                            const SizedBox(height: 10),
                            _buildRecentAlertsSection(),
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroStatusCard(StatusModel status) {
    Color cardColor;
    Color textColor = Colors.white;
    IconData icon;
    String title;
    String sub;

    if (!status.online) {
      cardColor = Colors.grey.shade700;
      icon = Icons.videocam_off_rounded;
      title = 'MẤT KẾT NỐI CAMERA';
      sub = 'Không nhận được tín hiệu hình ảnh';
    } else if (status.fallCount > 0) {
      cardColor = AppColors.danger;
      icon = Icons.warning_rounded;
      title = 'CẢNH BÁO TÉ NGÃ!';
      sub = 'Phát hiện tư thế té ngã bất thường';
    } else if (status.personCount == 0 &&
        _noPersonStartTime != null &&
        DateTime.now().difference(_noPersonStartTime!).inMinutes >= 10) {
      cardColor = AppColors.yellow;
      textColor = AppColors.navy;
      icon = Icons.person_off_rounded;
      title = 'KHÔNG CÓ NGƯỜI';
      sub = 'Phòng trống liên tục hơn 10 phút';
    } else {
      cardColor = AppColors.safe;
      icon = Icons.verified_user_rounded;
      title = 'AN TOÀN';
      sub = '${status.personCount} người trong tầm quan sát';
    }

    return Card(
      color: cardColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
        child: Column(
          children: [
            Icon(icon, size: 52, color: textColor),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                color: textColor,
                fontSize: 22,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              sub,
              style: TextStyle(color: textColor.withValues(alpha: 0.85), fontSize: 13),
            ),
            if (status.fallCount > 0) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.danger,
                ),
                onPressed: () => context.push(AppRoutes.fallAlert),
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Xem chi tiết cảnh báo', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
            if (!status.online) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white),
                ),
                onPressed: () => _cameraRepo.reconnect(),
                icon: const Icon(Icons.refresh),
                label: const Text('Thử kết nối lại'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMetricsRow(StatusModel status) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          _buildChip(
            icon: Icons.people_alt_rounded,
            label: '${status.personCount} người',
            color: AppColors.teal,
          ),
          const SizedBox(width: 8),
          _buildChip(
            icon: Icons.speed_rounded,
            label: status.fps != null ? '${status.fps!.toStringAsFixed(1)} FPS' : '-- FPS',
            color: AppColors.cyan,
          ),
          const SizedBox(width: 8),
          _buildChip(
            icon: Icons.timer_outlined,
            label: status.frameAgeMs != null ? '${status.frameAgeMs}ms' : '--ms',
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }

  Widget _buildChip({required IconData icon, required String label, required Color color}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).cardTheme.color,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  /// Lối tắt sang tab Trợ lý và lịch sử Cảnh báo
  Widget _buildQuickActions() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _buildQuickActionTile(
            icon: Icons.forum_rounded,
            title: 'Trợ lý',
            subtitle: 'Hỏi đáp, hướng dẫn',
            onTap: () => context.go(AppRoutes.assistant),
          ),
          const SizedBox(width: 10),
          _buildQuickActionTile(
            icon: Icons.history_rounded,
            title: 'Lịch sử',
            subtitle: 'Các lần té ngã',
            onTap: () => context.go(AppRoutes.alerts),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: Theme.of(context).cardTheme.color,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.teal.withValues(alpha: 0.15),
                  child: Icon(icon, size: 20, color: AppColors.teal),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      Text(
                        subtitle,
                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCameraPreviewCard() {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go(AppRoutes.camera),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  const Icon(Icons.videocam_rounded, size: 20, color: AppColors.teal),
                  const SizedBox(width: 8),
                  const Text('Khung hình trực tiếp', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const Spacer(),
                  Text('Xem đầy đủ', style: TextStyle(color: AppColors.teal, fontSize: 12, fontWeight: FontWeight.bold)),
                  const Icon(Icons.chevron_right, size: 16, color: AppColors.teal),
                ],
              ),
            ),
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                color: Colors.black87,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Icon(Icons.play_circle_outline_rounded, size: 48, color: Colors.white70),
                    Positioned(
                      top: 10,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.danger,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.fiber_manual_record, size: 10, color: Colors.white),
                            SizedBox(width: 4),
                            Text('TRỰC TIẾP', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentAlertsSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.history_rounded, size: 20, color: AppColors.teal),
                const SizedBox(width: 8),
                const Text('Lịch sử cảnh báo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const Spacer(),
                TextButton(
                  onPressed: () => context.go(AppRoutes.alerts),
                  child: const Text('Xem tất cả'),
                ),
              ],
            ),
            if (_recentAlerts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Chưa có cảnh báo nào.', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
              )
            else
              ..._recentAlerts.map((alert) => _buildAlertRow(alert)),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertRow(AlertModel alert) {
    final isFall = alert.type == AlertType.fall;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: (isFall ? AppColors.danger : AppColors.yellow).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              isFall ? Icons.warning_rounded : Icons.info_outline_rounded,
              color: isFall ? AppColors.danger : Colors.orange,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(alert.type.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                Text(
                  '${alert.time.hour.toString().padLeft(2, '0')}:${alert.time.minute.toString().padLeft(2, '0')} - ${_formatDate(alert.time)}',
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
                ),
              ],
            ),
          ),
          Text(
            alert.statusLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: alert.acknowledged ? AppColors.safe : AppColors.danger,
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime d) => '${d.day}/${d.month}/${d.year}';
}
