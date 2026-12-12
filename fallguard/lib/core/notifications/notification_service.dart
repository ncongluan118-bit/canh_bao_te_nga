import 'dart:async';
import 'dart:io' show Platform;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import '../../firebase_options.dart';
import '../../features/node/domain/node_status_model.dart';
import '../constants/app_constants.dart';
import '../firebase/system_db.dart';

/// Thông báo FCM khi app chạy nền / đã tắt: hệ điều hành tự hiện từ phần `notification` của tin.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

/// Thông báo té ngã & trạng thái node (thiết kế v2).
///  * FCM topic `fall_alerts`: Server (hoặc Cloud Function khi node ghi thẳng Firebase) gửi → có thông báo
///    cả khi app chạy nền.
///  * Khi app đang mở: lắng nghe Firebase để báo ngay node mất kết nối / có kết nối lại.
class NotificationService {
  NotificationService._();
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;

  static const topic = 'fall_alerts';
  final _local = FlutterLocalNotificationsPlugin();
  final Set<String> _shownAlerts = {};
  GoRouter? _router;
  bool _ready = false;
  bool? _nodeOnline;
  Timer? _nodeTimer;
  StreamSubscription? _nodeSub;

  bool get _supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> init(GoRouter router) async {
    _router = router;
    if (!_supported || _ready || Firebase.apps.isEmpty) return;
    _ready = true;
    try {
      await _local.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (r) => _open(r.payload),
      );
      await _local
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(const AndroidNotificationChannel(
            AppConstants.fcmChannelId,
            AppConstants.fcmChannelName,
            description: AppConstants.fcmChannelDesc,
            importance: Importance.max,
          ));

      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      final fcm = FirebaseMessaging.instance;
      await fcm.requestPermission(alert: true, sound: true, badge: true, criticalAlert: true);
      await fcm.subscribeToTopic(topic);

      FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        if (n != null) _show(m.data['alertId'] ?? m.messageId ?? '', n.title ?? '', n.body ?? '', m.data);
      });
      FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(m.data['alertId']));
      final initial = await fcm.getInitialMessage();
      if (initial != null) _open(initial.data['alertId']);
    } catch (e) {
      debugPrint('[Notify] Không khởi tạo được thông báo: $e');
    }
  }

  /// Bắt đầu theo dõi trạng thái node (gọi sau khi đã kết nối hệ thống thật, không phải Demo).
  void watchNode() {
    if (!_supported || _nodeSub != null) return;
    _nodeSub = SystemDb().node.listen(_checkNode);
    // node im lặng thì Firebase không phát sự kiện mới -> tự kiểm tra định kỳ
    _nodeTimer = Timer.periodic(const Duration(seconds: 5), (_) => _checkNode(SystemDb().lastNode));
  }

  void _checkNode(NodeStatusModel n) {
    if (n.lastUpdate == null) return;
    final online = n.isOnline();
    if (_nodeOnline != null && online != _nodeOnline) {
      if (online) {
        _show('node', '✅ Node đã kết nối lại', 'Đang gửi qua ${n.routeLabel}.', const {'type': 'node'});
      } else {
        _show('node', '📴 Node té ngã MẤT KẾT NỐI',
            'Không nhận được bản tin từ node. Kiểm tra pin và mạng Wi-Fi/4G.', const {'type': 'node'});
      }
    }
    _nodeOnline = online;
  }

  Future<void> _show(String key, String title, String body, Map<String, dynamic> data) async {
    final isFall = data['type'] == 'fall';
    final dedupeKey = '$key|$title';
    if (isFall && !_shownAlerts.add(dedupeKey)) return;
    await _local.show(
      key.hashCode & 0x7fffffff,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          AppConstants.fcmChannelId,
          AppConstants.fcmChannelName,
          channelDescription: AppConstants.fcmChannelDesc,
          importance: Importance.max,
          priority: Priority.high,
          fullScreenIntent: isFall,
          category: isFall ? AndroidNotificationCategory.alarm : AndroidNotificationCategory.status,
        ),
        iOS: const DarwinNotificationDetails(presentSound: true, presentAlert: true),
      ),
      payload: isFall ? data['alertId']?.toString() : null,
    );
  }

  void _open(String? alertId) {
    if (alertId == null || alertId.isEmpty) return;
    _router?.push('/fall-alert?alertId=${Uri.encodeQueryComponent(alertId)}');
  }

  Future<void> stop() async {
    await _nodeSub?.cancel();
    _nodeSub = null;
    _nodeTimer?.cancel();
    _nodeOnline = null;
    if (_supported && _ready) {
      try {
        await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
      } catch (_) {}
    }
  }
}
