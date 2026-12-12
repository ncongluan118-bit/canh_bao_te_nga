import 'models/alert_model.dart';

/// Hợp đồng Repository quản lý cảnh báo té ngã
abstract class AlertRepository {
  Future<List<AlertModel>> list();
  String imageUrl(String filename);
  Future<void> delete(String filename);
  Stream<AlertModel> watchNew();
  Future<void> acknowledge(String id, {bool falseAlarm = false});
}
