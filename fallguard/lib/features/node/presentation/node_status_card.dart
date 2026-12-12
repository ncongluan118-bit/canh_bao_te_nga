import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../../../core/firebase/system_db.dart';
import '../domain/node_status_model.dart';

/// Thẻ trạng thái node cảm biến đeo ngực: kết nối, đường gửi (Wi-Fi/4G), pin, sóng.
class NodeStatusCard extends StatefulWidget {
  const NodeStatusCard({super.key});

  @override
  State<NodeStatusCard> createState() => _NodeStatusCardState();
}

class _NodeStatusCardState extends State<NodeStatusCard> {
  late NodeStatusModel _node = SystemDb().lastNode;
  StreamSubscription? _sub;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _sub = SystemDb().node.listen((n) => setState(() => _node = n));
    // cập nhật "x giây trước" và trạng thái mất kết nối khi node im lặng
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  String _ago(DateTime t) {
    final s = DateTime.now().difference(t).inSeconds;
    if (s < 60) return '$s giây trước';
    if (s < 3600) return '${s ~/ 60} phút trước';
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} ${t.day}/${t.month}';
  }

  @override
  Widget build(BuildContext context) {
    final n = _node;
    final hasData = n.lastUpdate != null;
    final online = n.isOnline();
    final color = !hasData ? Colors.grey : (online ? AppColors.safe : AppColors.danger);
    final battery = n.battery;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.sensors_rounded, color: AppColors.teal),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Node cảm biến té ngã', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    !hasData ? 'Chưa có dữ liệu' : (online ? '● Đang kết nối' : '● MẤT KẾT NỐI'),
                    style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            if (hasData) ...[
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _info(Icons.alt_route_rounded, online ? n.routeLabel : '—', 'Đường gửi'),
                  _info(
                    battery == null
                        ? Icons.battery_unknown_rounded
                        : battery <= 20
                            ? Icons.battery_alert_rounded
                            : Icons.battery_std_rounded,
                    battery == null ? 'Đang đo' : '$battery %',
                    'Pin',
                    color: battery != null && battery <= 20 ? AppColors.danger : null,
                  ),
                  _info(n.net == '4g' ? Icons.signal_cellular_alt_rounded : Icons.wifi_rounded,
                      n.rssi != null ? '${n.rssi} dBm' : '—', 'Sóng'),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Bản tin gần nhất: ${_ago(n.lastUpdate!)}'
                '${n.hasServerLink && !n.serverSeesNode ? ' · Server không thấy node' : ''}',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Node chưa gửi dữ liệu. Kiểm tra node đã bật và cấu hình Wi-Fi.',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _info(IconData icon, String value, String label, {Color? color}) {
    return Column(
      children: [
        Icon(icon, size: 20, color: color ?? AppColors.teal),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: color)),
        Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
      ],
    );
  }
}
