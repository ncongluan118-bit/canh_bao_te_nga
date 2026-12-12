import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../../../core/network/server_config_service.dart';
import '../../../shared/widgets/loading_skeleton.dart';
import '../../../shared/widgets/empty_view.dart';
import '../domain/alert_repository.dart';
import '../domain/models/alert_model.dart';

/// Tab Lịch sử Cảnh báo
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  AlertRepository get _alertRepo => ServerConfigService().alertRepository;
  List<AlertModel>? _alerts;
  bool _isLoading = true;
  AlertType? _selectedFilter;

  @override
  void initState() {
    super.initState();
    _loadAlerts();
  }

  Future<void> _loadAlerts() async {
    setState(() => _isLoading = true);
    try {
      await ServerConfigService().loadFromPrefs();
      final list = await _alertRepo.list();
      if (mounted) {
        setState(() {
          _alerts = list;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _alerts = _alerts ?? [];
          _isLoading = false;
        });
      }
    }
  }

  List<AlertModel> get _filteredList {
    if (_alerts == null) return [];
    if (_selectedFilter == null) return _alerts!;
    return _alerts!.where((a) => a.type == _selectedFilter).toList();
  }

  void _showDetailDialog(AlertModel alert) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(alert.type.label, style: const TextStyle(fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (alert.filename != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: InteractiveViewer(
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.network(
                      _alertRepo.imageUrl(alert.filename!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: Colors.black12,
                        child: const Icon(Icons.broken_image, size: 40),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text('Thời gian: ${_formatDateTime(alert.time)}'),
            Text('Trạng thái: ${alert.statusLabel}'),
            if (alert.summary.isNotEmpty) Text('Chi tiết: ${alert.summary}'),
            if (alert.persons != null) Text('Camera thấy: ${alert.persons} người'),
            for (final step in alert.timeline)
              Text('• ${step.time.hour.toString().padLeft(2, '0')}:${step.time.minute.toString().padLeft(2, '0')}:${step.time.second.toString().padLeft(2, '0')} — ${step.label}',
                  style: const TextStyle(fontSize: 13)),
            if (alert.acknowledgedBy != null) Text('Người xử lý: ${alert.acknowledgedBy}'),
          ],
        ),
        actions: [
          if (ServerConfigService().isDemoMode)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await _alertRepo.delete(alert.filename ?? alert.id);
                _loadAlerts();
              },
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              child: const Text('Xóa cảnh báo'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch sử cảnh báo'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Làm mới',
            onPressed: _loadAlerts,
          ),
        ],
      ),
      body: Column(
        children: [
          _buildFilterChips(),
          Expanded(
            child: _isLoading
                ? const SkeletonLoader(itemCount: 5)
                : _filteredList.isEmpty
                    ? const EmptyView(
                        message: 'Không có cảnh báo nào',
                        subMessage: 'Hệ thống tự động ghi nhận khi phát hiện rủi ro',
                      )
                    : RefreshIndicator(
                        onRefresh: _loadAlerts,
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: _filteredList.length,
                          itemBuilder: (context, index) {
                            final item = _filteredList[index];
                            return _buildAlertCard(item);
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          FilterChip(
            label: const Text('Tất cả'),
            selected: _selectedFilter == null,
            onSelected: (_) => setState(() => _selectedFilter = null),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('Té ngã'),
            selected: _selectedFilter == AlertType.fall,
            onSelected: (_) => setState(() => _selectedFilter = AlertType.fall),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('Nhắc vận động'),
            selected: _selectedFilter == AlertType.inactivity,
            onSelected: (_) => setState(() => _selectedFilter = AlertType.inactivity),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('SOS'),
            selected: _selectedFilter == AlertType.sos,
            onSelected: (_) => setState(() => _selectedFilter = AlertType.sos),
          ),
        ],
      ),
    );
  }

  Widget _buildAlertCard(AlertModel alert) {
    final isFall = alert.type == AlertType.fall;
    return Card(
      child: ListTile(
        onTap: () => _showDetailDialog(alert),
        leading: CircleAvatar(
          backgroundColor: (isFall ? AppColors.danger : AppColors.yellow).withValues(alpha: 0.15),
          child: Icon(
            isFall ? Icons.warning_rounded : Icons.info_outline_rounded,
            color: isFall ? AppColors.danger : Colors.orange,
          ),
        ),
        title: Text(alert.type.label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: Text(_formatDateTime(alert.time), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: (alert.acknowledged ? AppColors.safe : AppColors.danger).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            alert.statusLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: alert.acknowledged ? AppColors.safe : AppColors.danger,
            ),
          ),
        ),
      ),
    );
  }

  String _formatDateTime(DateTime d) {
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} - ${d.day}/${d.month}/${d.year}';
  }
}
