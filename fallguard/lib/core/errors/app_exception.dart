/// Các loại lỗi tùy biến trong ứng dụng Cảnh báo té ngã (canh_bao_te_nga)
sealed class AppException implements Exception {
  final String message;
  const AppException(this.message);

  @override
  String toString() => message;
}

class NetworkException extends AppException {
  const NetworkException([super.message = 'Không có kết nối mạng. Vui lòng kiểm tra lại.']);
}

class ServerException extends AppException {
  final int? statusCode;
  const ServerException(super.message, {this.statusCode});
}

class TimeoutException extends AppException {
  const TimeoutException([super.message = 'Yêu cầu quá thời gian chờ (Timeout). Vui lòng thử lại.']);
}

class ParseException extends AppException {
  const ParseException([super.message = 'Dữ liệu phản hồi không đúng cấu trúc mong đợi.']);
}

class ConfigException extends AppException {
  const ConfigException([super.message = 'Chưa cấu hình máy chủ. Vui lòng kiểm tra trong Cài đặt.']);
}

class FirebaseAppException extends AppException {
  const FirebaseAppException(super.message);
}

class IotTimeoutException extends AppException {
  const IotTimeoutException([super.message = 'Thiết bị không phản hồi lệnh trong thời gian cho phép (8 giây).']);
}
