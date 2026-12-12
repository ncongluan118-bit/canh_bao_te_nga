import 'dart:async';
import '../domain/alert_repository.dart';
import '../domain/models/alert_model.dart';

/// Bản Mock của AlertRepository với khả năng cách ly dữ liệu độc lập theo từng tài khoản
class MockAlertRepository implements AlertRepository {
  static final MockAlertRepository _instance = MockAlertRepository._internal();
  factory MockAlertRepository() => _instance;
  MockAlertRepository._internal();

  final _newAlertController = StreamController<AlertModel>.broadcast();
  
  // Dữ liệu cảnh báo được lưu biệt lập theo từng userId
  final Map<String, List<AlertModel>> _userAlerts = {};
  String _currentUserId = 'default';

  List<AlertModel> get _alerts {
    return _userAlerts.putIfAbsent(_currentUserId, () => []);
  }

  /// Chuyển đổi sang tài khoản mới, hoàn toàn cách ly với tài khoản cũ
  void resetForUser(String? userId) {
    _currentUserId = userId ?? 'guest_default';
    // Tài khoản mới bắt đầu với danh sách cảnh báo trống rỗng hoặc riêng biệt
    _userAlerts.putIfAbsent(_currentUserId, () => []);
  }

  /// Xóa sạch toàn bộ dữ liệu cảnh báo của tài khoản khi đăng xuất
  void clearForUser(String userId) {
    _userAlerts.remove(userId);
  }

  @override
  Future<List<AlertModel>> list() async {
    await Future.delayed(const Duration(milliseconds: 200));
    return List.unmodifiable(_alerts);
  }

  @override
  String imageUrl(String filename) {
    return 'https://picsum.photos/seed/$filename/640/360';
  }

  @override
  Future<void> delete(String filename) async {
    await Future.delayed(const Duration(milliseconds: 200));
    _alerts.removeWhere((a) => a.filename == filename);
  }

  @override
  Stream<AlertModel> watchNew() => _newAlertController.stream;

  @override
  Future<void> acknowledge(String id, {bool falseAlarm = false}) async {
    await Future.delayed(const Duration(milliseconds: 150));
    final index = _alerts.indexWhere((a) => a.id == id);
    if (index != -1) {
      _alerts[index] = _alerts[index].copyWith(
        acknowledged: true,
        falseAlarm: falseAlarm,
        acknowledgedAt: DateTime.now(),
        acknowledgedBy: 'Người chăm sóc',
      );
    }
  }

  /// Kích hoạt té ngã giả lập cho chế độ Demo của tài khoản hiện tại
  void simulateFall() {
    final alert = AlertModel(
      id: 'fall_${DateTime.now().millisecondsSinceEpoch}',
      time: DateTime.now(),
      filename: 'fall_simulated_${DateTime.now().millisecondsSinceEpoch}.jpg',
      type: AlertType.fall,
      acknowledged: false,
      falseAlarm: false,
    );
    _alerts.insert(0, alert);
    _newAlertController.add(alert);
  }

  void dispose() {
    _newAlertController.close();
  }
}
