import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../app/theme.dart';
import '../data/mock_iot_repository.dart';
import '../domain/models/iot_state_model.dart';

/// Tab Điều khiển Thiết bị IoT
class IotScreen extends StatefulWidget {
  const IotScreen({super.key});

  @override
  State<IotScreen> createState() => _IotScreenState();
}

class _IotScreenState extends State<IotScreen> {
  final _iotRepo = MockIotRepository();
  IotStateModel? _state;
  final Map<IotTarget, bool> _sending = {};
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _iotRepo.watchState().listen((s) {
      if (mounted) setState(() => _state = s);
    });
  }

  Future<void> _sendCommand(IotTarget target, String action) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${action == 'on' ? 'Bật' : 'Tắt'} ${target.label}?'),
        content: Text('Bạn có chắc chắn muốn ${action == 'on' ? 'bật' : 'tắt'} ${target.label} không?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xác nhận')),
        ],
      ),
    );

    if (confirm != true) return;

    HapticFeedback.lightImpact();
    setState(() {
      _sending[target] = true;
      _errorMessage = null;
    });

    try {
      await _iotRepo.send(target, action);
      if (mounted) HapticFeedback.mediumImpact();
    } catch (e) {
      if (mounted) setState(() => _errorMessage = '$e');
    } finally {
      if (mounted) setState(() => _sending[target] = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;

    return Scaffold(
      appBar: AppBar(title: const Text('Thiết bị IoT nhà ở')),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              children: [
                if (_errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.dangerLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline, color: AppColors.danger, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(_errorMessage!, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () => setState(() => _errorMessage = null),
                          ),
                        ],
                      ),
                    ),
                  ),
                _buildEsp32Card(s),
                _buildDeviceSwitchCard(
                  title: 'Đèn nhà vệ sinh',
                  subtitle: 'Tự động chiếu sáng hoặc bật thủ công',
                  icon: Icons.lightbulb_rounded,
                  isOn: s.bathroomLight,
                  isSending: _sending[IotTarget.bathroomLight] ?? false,
                  onChanged: (val) => _sendCommand(IotTarget.bathroomLight, val ? 'on' : 'off'),
                ),
                _buildAlarmControlCard(s),
                _buildAutoModeCard(s),
                _buildCommandLogCard(),
              ],
            ),
    );
  }

  Widget _buildEsp32Card(IotStateModel s) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.memory_rounded, size: 22, color: AppColors.teal),
                const SizedBox(width: 8),
                const Text('Mạch điều khiển Vietduino ESP32', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (s.esp32Online ? AppColors.safe : Colors.grey).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    s.esp32Online ? '● Trực tuyến' : '● Mất kết nối',
                    style: TextStyle(
                      color: s.esp32Online ? AppColors.safe : Colors.grey,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildInfoCol('Kết nối', s.network.label, Icons.wifi_rounded),
                _buildInfoCol('Nguồn điện', s.powerSource.label, Icons.power_rounded),
                _buildInfoCol('Pin dự phòng', s.batteryPercent != null ? '${s.batteryPercent}%' : 'Không có', Icons.battery_std_rounded),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCol(String label, String val, IconData icon) {
    return Column(
      children: [
        Icon(icon, size: 18, color: AppColors.teal),
        const SizedBox(height: 4),
        Text(val, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
      ],
    );
  }

  Widget _buildDeviceSwitchCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isOn,
    required bool isSending,
    required ValueChanged<bool> onChanged,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: (isOn ? Colors.amber : Colors.grey).withValues(alpha: 0.15),
              radius: 22,
              child: Icon(icon, color: isOn ? Colors.amber : Colors.grey),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  Text(subtitle, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                ],
              ),
            ),
            if (isSending)
              const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
            else
              Switch(
                value: isOn,
                activeThumbColor: AppColors.teal,
                onChanged: onChanged,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlarmControlCard(IotStateModel s) {
    final isSending = _sending[IotTarget.alarm] ?? false;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.notifications_active_rounded, size: 20, color: AppColors.danger),
                const SizedBox(width: 8),
                const Text('Còi hú & Đèn chớp cứu nạn', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const Spacer(),
                Text(
                  s.alarm ? 'ĐANG BÁO ĐỘNG' : 'Đang tắt',
                  style: TextStyle(
                    color: s.alarm ? AppColors.danger : AppColors.textSecondary,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isSending ? null : () => _sendCommand(IotTarget.alarm, 'on'),
                    icon: const Icon(Icons.volume_up_rounded, size: 18),
                    label: const Text('Thử còi (2s)'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                    onPressed: isSending || !s.alarm ? null : () => _sendCommand(IotTarget.alarm, 'off'),
                    icon: const Icon(Icons.volume_off_rounded, size: 18),
                    label: const Text('Tắt còi ngay'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAutoModeCard(IotStateModel s) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFE0F7FA),
              radius: 22,
              child: Icon(Icons.auto_mode_rounded, color: AppColors.teal),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Chế độ đèn tự động', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  Text('Tự động bật sáng đèn khi phát hiện bệnh nhân rời giường đi WC', style: TextStyle(color: AppColors.textSecondary, fontSize: 11)),
                ],
              ),
            ),
            Switch(
              value: s.autoMode,
              activeThumbColor: AppColors.teal,
              onChanged: (val) => _sendCommand(IotTarget.autoMode, val ? 'on' : 'off'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCommandLogCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.history_rounded, size: 20, color: AppColors.teal),
                SizedBox(width: 8),
                Text('Nhật ký điều khiển gần đây', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              ],
            ),
            const SizedBox(height: 10),
            StreamBuilder<List<IotCommand>>(
              stream: _iotRepo.watchCommandLog(),
              builder: (context, snapshot) {
                final logs = snapshot.data ?? [];
                if (logs.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Chưa có thao tác nào trong phiên.', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                  );
                }
                return Column(
                  children: logs.take(6).map((cmd) {
                    final isDone = cmd.status == IotCommandStatus.done;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(
                            isDone ? Icons.check_circle_outline : Icons.error_outline,
                            size: 16,
                            color: isDone ? AppColors.safe : AppColors.danger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text('${cmd.target}: ${cmd.action}', style: const TextStyle(fontSize: 12)),
                          ),
                          Text(
                            '${cmd.ts.hour.toString().padLeft(2, '0')}:${cmd.ts.minute.toString().padLeft(2, '0')}',
                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
