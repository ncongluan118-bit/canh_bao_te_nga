import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../errors/app_exception.dart';

/// Singleton Dio Client quản lý kết nối HTTP tới backend
class DioClient {
  DioClient._();
  static final DioClient _instance = DioClient._();
  factory DioClient() => _instance;

  Dio? _dio;
  String? _baseUrl;
  String? _apiKey;

  String? get baseUrl => _baseUrl;
  String? get apiKey => _apiKey;
  bool get isConfigured => _dio != null && _baseUrl != null && _baseUrl!.isNotEmpty;

  Dio configure({required String baseUrl, String? apiKey}) {
    _baseUrl = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    _apiKey = apiKey;
    _dio = _buildDio();
    return _dio!;
  }

  Dio get dio {
    if (_dio == null) throw const ConfigException();
    return _dio!;
  }

  Dio _buildDio() {
    final dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl ?? '',
        connectTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 6),
        sendTimeout: const Duration(seconds: 4),
        headers: {
          'Accept': 'application/json',
          if (_apiKey != null && _apiKey!.isNotEmpty) ...{
            'X-API-Key': _apiKey!,
            'X-Admin-Token': _apiKey!,
          },
        },
      ),
    );

    if (kDebugMode) {
      dio.interceptors.add(
        LogInterceptor(
          requestBody: false,
          responseBody: false,
          logPrint: (obj) => debugPrint('[CanhBaoTeNga Dio] $obj'),
        ),
      );
    }

    dio.interceptors.add(
      InterceptorsWrapper(
        onError: (DioException e, ErrorInterceptorHandler handler) {
          final mapped = _mapError(e);
          handler.reject(
            DioException(
              requestOptions: e.requestOptions,
              error: mapped,
              message: mapped.message,
              type: e.type,
            ),
          );
        },
      ),
    );

    return dio;
  }

  AppException _mapError(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const TimeoutException();
      case DioExceptionType.connectionError:
        return const NetworkException('Không thể kết nối tới máy chủ AI.');
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode;
        return ServerException('Máy chủ báo lỗi HTTP $code', statusCode: code);
      default:
        return NetworkException(e.message ?? 'Lỗi kết nối không xác định.');
    }
  }

  void dispose() {
    _dio?.close();
    _dio = null;
  }
}
