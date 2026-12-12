import '../constants/app_constants.dart';

/// Tiện ích ánh xạ và chuẩn hóa tư thế từ backend
class PostureMapper {
  PostureMapper._();

  /// Ánh xạ tư thế không dấu từ server sang tiếng Việt có dấu
  static String toVietnamese(String? posture) {
    if (posture == null || posture.trim().isEmpty) return 'Không rõ';
    return AppConstants.postureMap[posture.trim()] ?? posture;
  }

  /// Kiểm tra có phải trạng thái té ngã hay không
  static bool isFallen(String? posture) {
    if (posture == null) return false;
    final lower = posture.toLowerCase();
    return lower.contains('te nga') || lower.contains('nam');
  }
}
