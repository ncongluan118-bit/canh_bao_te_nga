import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../auth/data/auth_service.dart';
import '../domain/alert_repository.dart';
import '../domain/models/alert_model.dart';

/// Triển khai AlertRepository kết nối Flask AI Server (/alerts)
/// và tự động lưu bền vững lịch sử cảnh báo vào bộ nhớ máy của ứng dụng
class HttpAlertRepository implements AlertRepository {
  HttpAlertRepository._();
  static final HttpAlertRepository _instance = HttpAlertRepository._();
  factory HttpAlertRepository() => _instance;

  final _newAlertController = StreamController<AlertModel>.broadcast();
  final Set<String> _knownIds = {};
  bool _initializedKnown = false;

  String get _storageKey {
    final userId = AuthService().currentUser?.id ?? 'default';
    return AppConstants.userKey(userId, 'saved_alerts_history');
  }

  Future<List<AlertModel>> _loadLocalHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => AlertModel.fromLocalMap(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveLocalHistory(List<AlertModel> alerts) async {
    final prefs = await SharedPreferences.getInstance();
    final capped = alerts.take(AppConstants.maxAlertHistory).toList();
    await prefs.setString(
      _storageKey,
      jsonEncode(capped.map((a) => a.toMap()).toList()),
    );
  }

  @override
  Future<List<AlertModel>> list({String? camId}) async {
    final localList = await _loadLocalHistory();
    final localById = {for (final a in localList) a.id: a};

    List<AlertModel> serverAlerts = [];
    try {
      final res = await DioClient().dio.get('/api/alerts');
      final raw = res.data as List<dynamic>? ?? [];
      serverAlerts = raw.map((item) {
        final map = item as Map<String, dynamic>;
        final model = AlertModel.fromFirebaseJson(map['id'].toString(), map);
        final existing = localById[model.id];
        if (existing != null && !model.acknowledged) {
          return model.copyWith(
            acknowledged: existing.acknowledged,
            falseAlarm: existing.falseAlarm,
            acknowledgedAt: existing.acknowledgedAt,
            acknowledgedBy: existing.acknowledgedBy,
          );
        }
        return model;
      }).toList();
    } catch (_) {
      // Nếu mất kết nối tạm thời tới server, vẫn trả về lịch sử đã lưu trong app
      return camId != null && camId.isNotEmpty
          ? localList.where((a) => a.camId == camId).toList()
          : localList;
    }

    // Hợp nhất danh sách từ server với lịch sử lưu trong app (không làm mất cảnh báo cũ)
    final mergedMap = <String, AlertModel>{};
    for (final a in serverAlerts) {
      mergedMap[a.id] = a;
    }
    for (final a in localList) {
      mergedMap.putIfAbsent(a.id, () => a);
    }

    final merged = mergedMap.values.toList()
      ..sort((a, b) => b.time.compareTo(a.time));

    await _saveLocalHistory(merged);

    if (!_initializedKnown) {
      _knownIds.addAll(merged.map((a) => a.id));
      _initializedKnown = true;
    } else {
      for (final alert in serverAlerts) {
        if (!_knownIds.contains(alert.id)) {
          _knownIds.add(alert.id);
          _newAlertController.add(alert);
        }
      }
    }

    return camId != null && camId.isNotEmpty
        ? merged.where((a) => a.camId == camId).toList()
        : merged;
  }

  @override
  String imageUrl(String filename) {
    final base = DioClient().baseUrl ?? '';
    if (base.isEmpty) return '';
    return DioClient().withToken('$base/alerts/${Uri.encodeComponent(filename)}');
  }

  @override
  Future<void> delete(String filename) async {
    // Chỉ hiển thị dữ liệu từ máy chủ, không xóa dữ liệu trên máy chủ
  }

  @override
  Stream<AlertModel> watchNew() => _newAlertController.stream;

  @override
  Future<void> acknowledge(String id, {bool falseAlarm = false}) async {
    try {
      await DioClient().dio.post('/api/alerts/${Uri.encodeComponent(id)}/ack',
          data: {'by': AuthService().currentUser?.displayName ?? 'app', 'falseAlarm': falseAlarm});
    } catch (_) {
      // mất mạng: vẫn lưu trạng thái trong máy
    }
    final localList = await _loadLocalHistory();
    final idx = localList.indexWhere((a) => a.id == id);
    if (idx != -1) {
      localList[idx] = localList[idx].copyWith(
        acknowledged: true,
        falseAlarm: falseAlarm,
        acknowledgedAt: DateTime.now(),
        acknowledgedBy: 'Người chăm sóc',
      );
      await _saveLocalHistory(localList);
    }
  }

  void resetState() {
    _knownIds.clear();
    _initializedKnown = false;
  }
}
