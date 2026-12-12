import 'package:shared_preferences/shared_preferences.dart';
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

  AlertRepository get alertRepository =>
      _isDemoMode ? MockAlertRepository() : HttpAlertRepository();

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
      DioClient().configure(baseUrl: _serverUrl, apiKey: _apiKey);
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

    DioClient().configure(baseUrl: cleanUrl, apiKey: cleanKey);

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
  }
}
