import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../firebase/system_db.dart';
import '../notifications/notification_service.dart';
import '../../features/alerts/data/firebase_alert_repository.dart';
import '../constants/app_constants.dart';
import 'dio_client.dart';
import '../../features/alerts/data/http_alert_repository.dart';
import '../../features/alerts/data/mock_alert_repository.dart';
import '../../features/alerts/domain/alert_repository.dart';
import '../../features/auth/data/auth_service.dart';
import '../../features/dashboard/data/http_camera_repository.dart';
import '../../features/dashboard/data/mock_camera_repository.dart';
import '../../features/dashboard/domain/camera_repository.dart';
import '../../features/dashboard/domain/models/camera_info_model.dart';

/// Quản lý cấu hình kết nối AI Server và chuyển đổi giữa dữ liệu máy chủ / Demo
class ServerConfigService {
  ServerConfigService._();
  static final ServerConfigService _instance = ServerConfigService._();
  factory ServerConfigService() => _instance;

  bool _isDemoMode = true;
  String _serverUrl = '';
  String _apiKey = '';

  bool get isDemoMode => _isDemoMode;
  String get serverUrl => _serverUrl;
  String get apiKey => _apiKey;

  CameraRepository get cameraRepository =>
      _isDemoMode ? MockCameraRepository() : HttpCameraRepository();

  /// Firebase dùng được khi đã khởi tạo và người dùng đã đăng nhập tài khoản Firebase.
  bool get firebaseReady =>
      Firebase.apps.isNotEmpty && fb.FirebaseAuth.instance.currentUser != null;

  AlertRepository get alertRepository {
    if (_isDemoMode) return MockAlertRepository();
    // v2: cảnh báo thời gian thực từ Firebase; dự phòng hỏi Server nếu chưa có Firebase
    return firebaseReady ? FirebaseAlertRepository() : HttpAlertRepository();
  }

  /// Đăng nhập Server bằng mật khẩu -> token có thời hạn. Server đồng thời cấp quyền
  /// cho tài khoản Firebase của app đọc dữ liệu hệ thống (cảnh báo, trạng thái node, danh bạ).
  Future<void> _login(String url, String password) async {
    DioClient().configure(baseUrl: url);
    final res = await DioClient().dio.post('/api/login', data: {
      'password': password,
      if (firebaseReady) 'firebase_uid': fb.FirebaseAuth.instance.currentUser!.uid,
    });
    final token = (res.data as Map)['token']?.toString();
    DioClient().configure(baseUrl: url, apiKey: token);
    if (firebaseReady) {
      SystemDb().start();
      NotificationService().watchNode();
    }
  }

  /// Đọc cấu hình từ SharedPreferences theo tài khoản hiện tại
  Future<void> loadFromPrefs() async {
    final userId = AuthService().currentUser?.id ?? 'default';
    final prefs = await SharedPreferences.getInstance();

    _isDemoMode = prefs.getBool(AppConstants.userKey(userId, AppConstants.keyDemoMode)) ??
        prefs.getBool(AppConstants.keyDemoMode) ??
        true;
    _serverUrl = prefs.getString(AppConstants.userKey(userId, AppConstants.keyServerUrl)) ??
        prefs.getString(AppConstants.keyServerUrl) ??
        '';
    _apiKey = prefs.getString(AppConstants.userKey(userId, AppConstants.keyApiKey)) ??
        prefs.getString(AppConstants.keyApiKey) ??
        '';

    if (!_isDemoMode && _serverUrl.isNotEmpty) {
      try {
        await _login(_serverUrl, _apiKey);
      } catch (e) {
        debugPrint('[ServerConfig] Chưa đăng nhập được Server: $e');
        DioClient().configure(baseUrl: _serverUrl);
        if (firebaseReady) SystemDb().start();   // vẫn nhận cảnh báo qua Firebase
      }
    }
  }

  /// Kiểm tra kết nối tới Flask AI Server và lưu cấu hình
  Future<List<CameraInfoModel>> connectAndSave({
    required String serverUrl,
    required String deviceId,
    String pairingCode = '',
    String apiKey = '',
  }) async {
    final cleanUrl = serverUrl.trim().endsWith('/')
        ? serverUrl.trim().substring(0, serverUrl.trim().length - 1)
        : serverUrl.trim();
    final cleanKey = apiKey.trim();

    // Đăng nhập bằng mật khẩu Server (sai mật khẩu -> lỗi 401)
    await _login(cleanUrl, cleanKey);

    // Gọi /cameras để xác nhận server đang hoạt động
    final cameras = await HttpCameraRepository().listCameras();
    HttpAlertRepository().resetState();

    final userId = AuthService().currentUser?.id ?? 'default';
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(AppConstants.userKey(userId, AppConstants.keyDeviceId), deviceId.trim());
    await prefs.setString(AppConstants.userKey(userId, AppConstants.keyPairingCode), pairingCode.trim());
    await prefs.setString(AppConstants.userKey(userId, AppConstants.keyServerUrl), cleanUrl);
    await prefs.setString(AppConstants.userKey(userId, AppConstants.keyApiKey), cleanKey);
    await prefs.setBool(AppConstants.userKey(userId, AppConstants.keyDemoMode), false);

    await prefs.setString(AppConstants.keyDeviceId, deviceId.trim());
    await prefs.setString(AppConstants.keyServerUrl, cleanUrl);
    await prefs.setString(AppConstants.keyApiKey, cleanKey);
    await prefs.setBool(AppConstants.keyDemoMode, false);

    _serverUrl = cleanUrl;
    _apiKey = cleanKey;
    _isDemoMode = false;

    return cameras;
  }

  /// Chuyển sang chế độ Demo (Mock)
  Future<void> enableDemoMode() async {
    final userId = AuthService().currentUser?.id ?? 'default';
    final prefs = await SharedPreferences.getInstance();

    await prefs.setBool(AppConstants.userKey(userId, AppConstants.keyDemoMode), true);
    await prefs.setBool(AppConstants.keyDemoMode, true);
    _isDemoMode = true;
    await FirebaseAlertRepository().reset();
    await NotificationService().stop();
    await SystemDb().stop();
  }
}
