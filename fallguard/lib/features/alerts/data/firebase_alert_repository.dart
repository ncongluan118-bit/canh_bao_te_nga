import 'dart:async';
import '../../../core/firebase/system_db.dart';
import '../../../core/network/dio_client.dart';
import '../../auth/data/auth_service.dart';
import '../domain/alert_repository.dart';
import '../domain/models/alert_model.dart';

/// Cảnh báo té ngã nhận THỜI GIAN THỰC từ Firebase (system/alerts) — kênh chính của thiết kế v2.
/// Hoạt động cả khi node không gặp Server (node ghi thẳng Firebase qua Wi-Fi/4G).
class FirebaseAlertRepository implements AlertRepository {
  FirebaseAlertRepository._();
  static final FirebaseAlertRepository _instance = FirebaseAlertRepository._();
  factory FirebaseAlertRepository() => _instance;

  final _newAlerts = StreamController<AlertModel>.broadcast();
  final Set<String> _known = {};
  StreamSubscription? _sub;
  bool _primed = false;

  void _ensureListening() {
    final db = SystemDb()..start();
    _sub ??= db.alerts.listen((map) {
      final models = _toModels(map);
      if (!_primed) {
        _known.addAll(models.map((a) => a.id));   // không báo lại cảnh báo cũ khi vừa mở app
        _primed = true;
        return;
      }
      for (final a in models) {
        if (_known.add(a.id) && !a.acknowledged) _newAlerts.add(a);
      }
    });
  }

  List<AlertModel> _toModels(Map<String, Map<dynamic, dynamic>> map) {
    return map.entries.map((e) => AlertModel.fromFirebaseJson(e.key, e.value)).toList()
      ..sort((a, b) => b.time.compareTo(a.time));
  }

  @override
  Future<List<AlertModel>> list() async {
    _ensureListening();
    if (SystemDb().lastAlerts.isEmpty) {
      try {
        await SystemDb().alerts.first.timeout(const Duration(seconds: 4));
      } catch (_) {/* chưa có dữ liệu */}
    }
    return _toModels(SystemDb().lastAlerts);
  }

  @override
  String imageUrl(String filename) {
    final base = DioClient().baseUrl ?? '';
    if (base.isEmpty) return '';
    return DioClient().withToken('$base/alerts/${Uri.encodeComponent(filename)}');
  }

  @override
  Future<void> delete(String filename) async {
    // Xoá cảnh báo cần mã quản trị trên web; app chỉ xem và xác nhận.
  }

  @override
  Stream<AlertModel> watchNew() {
    _ensureListening();
    return _newAlerts.stream;
  }

  @override
  Future<void> acknowledge(String id, {bool falseAlarm = false}) async {
    final by = AuthService().currentUser?.displayName ?? 'app';
    try {
      await DioClient().dio.post('/api/alerts/${Uri.encodeComponent(id)}/ack',
          data: {'by': by, 'falseAlarm': falseAlarm});
    } catch (_) {
      // Không gặp Server: ghi thẳng Firebase (luật cho phép người xem ghi trạng thái xử lý)
      await SystemDb().acknowledge(id, falseAlarm: falseAlarm, by: by);
    }
  }

  Future<void> reset() async {
    await _sub?.cancel();
    _sub = null;
    _known.clear();
    _primed = false;
  }
}
