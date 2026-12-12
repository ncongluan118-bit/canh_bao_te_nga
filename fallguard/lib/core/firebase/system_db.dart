import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import '../../features/node/domain/node_status_model.dart';

/// Kênh thời gian thực Firebase Realtime Database (thiết kế v2).
///
/// Cấu trúc dùng chung với Server, node ESP32-C3 và web:
///   system/alerts/<id>   cảnh báo té ngã (timeline/fall|still|status)
///   system/node/status   pin, RSSI, đường kết nối (wifi/4g), ai ghi (server/direct), ts, period_s
///   system/node/link     góc nhìn của Server: online/offline
///   system/contacts      danh bạ khẩn cấp (tối đa 3 số)
///
/// Tài khoản Firebase của app chỉ đọc được sau khi Server cấp quyền (đăng nhập đúng mật khẩu Server).
class SystemDb {
  SystemDb._();
  static final SystemDb _instance = SystemDb._();
  factory SystemDb() => _instance;

  DatabaseReference get _root => FirebaseDatabase.instance.ref('system');

  final _alerts = StreamController<Map<String, Map<dynamic, dynamic>>>.broadcast();
  final _node = StreamController<NodeStatusModel>.broadcast();
  final _contacts = StreamController<List<String>>.broadcast();
  final List<StreamSubscription> _subs = [];

  Map<String, Map<dynamic, dynamic>> lastAlerts = {};
  NodeStatusModel lastNode = NodeStatusModel.empty();
  List<String> lastContacts = [];
  bool get isListening => _subs.isNotEmpty;

  Stream<Map<String, Map<dynamic, dynamic>>> get alerts => _alerts.stream;
  Stream<NodeStatusModel> get node => _node.stream;
  Stream<List<String>> get contacts => _contacts.stream;

  Map<dynamic, dynamic> _status = {};
  Map<dynamic, dynamic> _link = {};

  /// Bắt đầu lắng nghe (gọi sau khi Server đã cấp quyền xem cho tài khoản này).
  void start() {
    if (isListening) return;
    try {
      _subs.add(_root.child('alerts').orderByChild('created').limitToLast(100).onValue.listen((e) {
        final raw = e.snapshot.value;
        final map = <String, Map<dynamic, dynamic>>{};
        if (raw is Map) {
          raw.forEach((k, v) {
            if (v is Map) map[k.toString()] = v;
          });
        }
        lastAlerts = map;
        _alerts.add(map);
      }, onError: _onError));
      _subs.add(_root.child('node/status').onValue.listen((e) {
        _status = e.snapshot.value is Map ? e.snapshot.value as Map : {};
        _emitNode();
      }, onError: _onError));
      _subs.add(_root.child('node/link').onValue.listen((e) {
        _link = e.snapshot.value is Map ? e.snapshot.value as Map : {};
        _emitNode();
      }, onError: _onError));
      _subs.add(_root.child('contacts').onValue.listen((e) {
        final v = e.snapshot.value;
        final nums = (v is Map && v['numbers'] is List)
            ? (v['numbers'] as List).map((x) => x.toString()).toList()
            : <String>[];
        lastContacts = nums;
        _contacts.add(nums);
      }, onError: _onError));
    } catch (e) {
      debugPrint('[SystemDb] Không lắng nghe được Firebase: $e');
    }
  }

  void _emitNode() {
    lastNode = NodeStatusModel.fromFirebase(_status, _link);
    _node.add(lastNode);
  }

  void _onError(Object e) => debugPrint('[SystemDb] $e');

  Future<void> acknowledge(String alertId, {required bool falseAlarm, required String by}) {
    return _root.child('alerts/$alertId').update({
      'acknowledged': true,
      'acknowledgedBy': by,
      'acknowledgedAt': ServerValue.timestamp,
      'falseAlarm': falseAlarm,
    });
  }

  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    lastAlerts = {};
    lastNode = NodeStatusModel.empty();
    lastContacts = [];
  }
}
