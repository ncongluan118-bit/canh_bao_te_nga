/// Các hằng số toàn ứng dụng Cảnh báo té ngã (canh_bao_te_nga)
class AppConstants {
  AppConstants._();

  // Thông tin ứng dụng
  static const String appName = 'Cảnh báo té ngã';
  static const String appVersion = '1.0.0';
  static const String packageName = 'vn.edu.iuh.canh_bao_te_nga';

  // Khóa lưu trữ
  static const String keyCurrentUser = 'current_user';
  static const String keyServerUrl = 'server_url';
  static const String keyApiKey = 'api_key';
  static const String keyDeviceId = 'device_id';
  static const String keyPairingCode = 'pairing_code';
  static const String keyDemoMode = 'demo_mode';
  static const String keyInvertJoystickY = 'invert_joystick_y';
  static const String keyStatusPollInterval = 'status_poll_interval';
  static const String keyWeatherLat = 'weather_lat';
  static const String keyWeatherLon = 'weather_lon';
  static const String keyWeatherCity = 'weather_city';
  static const String keyAssistantEndpoint = 'assistant_endpoint';
  static const String keyTtsEnabled = 'tts_enabled';
  static const String keyThemeMode = 'theme_mode';
  static const String keyFontSize = 'font_size';
  static const String keyEmergencyContacts = 'emergency_contacts';
  static const String keyFcmToken = 'fcm_token';

  // Cài đặt mặc định
  static const double defaultWeatherLat = 10.8231;
  static const double defaultWeatherLon = 106.6297;
  static const String defaultWeatherCity = 'TP. Hồ Chí Minh';
  static const int defaultStatusPollInterval = 1; // giây

  // Giới hạn
  static const int maxEmergencyContacts = 3;
  static const int maxAlertHistory = 300;
  static const int iotCommandTimeoutSeconds = 8;
  static const int inactivityWarningMinutes = 10;

  // Joystick & Camera
  static const double joystickSendIntervalMs = 100;
  static const double joystickMin = -1.0;
  static const double joystickMax = 1.0;
  static const double zoomMin = 1.0;
  static const double zoomMax = 4.0;
  static const double zoomStep = 0.2;
  static const double speedMin = 0.05;
  static const double speedMax = 1.0;

  // Keypoint COCO
  static const double keypointConfThreshold = 0.30;

  // Kênh thông báo Android
  static const String fcmChannelId = 'fall_alert';
  static const String fcmChannelName = 'Cảnh báo té ngã';
  static const String fcmChannelDesc = 'Thông báo khẩn cấp khi phát hiện té ngã';

  // Open-Meteo & Wiki
  static const String openMeteoBaseUrl = 'https://api.open-meteo.com/v1';
  static const String openMeteoGeoUrl = 'https://geocoding-api.open-meteo.com/v1';
  static const String wikipediaBaseUrl = 'https://vi.wikipedia.org/api/rest_v1';

  // Ánh xạ tư thế
  static const Map<String, String> postureMap = {
    'Dung': 'Đứng',
    'Ngoi': 'Ngồi',
    'Nam': 'Nằm',
    'Te nga': 'Té ngã',
    'Nam / Te nga': 'Nằm / Té ngã',
    'Cui': 'Cúi',
    'Cui / Nghieng nguoi': 'Cúi / Nghiêng người',
    'Nghieng nguoi': 'Nghiêng người',
    'Khong ro': 'Không rõ',
  };

  // Cặp nối khung xương 17 keypoints COCO
  static const List<List<int>> skeletonConnections = [
    [5, 6], [5, 7], [7, 9], [6, 8], [8, 10],
    [5, 11], [6, 12], [11, 12],
    [11, 13], [13, 15], [12, 14], [14, 16],
    [0, 1], [0, 2], [1, 3], [2, 4],
  ];

  /// Tạo khóa lưu trữ cô lập theo từng tài khoản người dùng
  static String userKey(String userId, String key) => '${userId}_$key';
}
