import '../../../core/network/dio_client.dart';
import '../domain/camera_repository.dart';
import '../domain/models/camera_info_model.dart';
import '../domain/models/status_model.dart';

/// Triển khai CameraRepository kết nối trực tiếp Flask AI Server (app.py)
class HttpCameraRepository implements CameraRepository {
  HttpCameraRepository._();
  static final HttpCameraRepository _instance = HttpCameraRepository._();
  factory HttpCameraRepository() => _instance;

  String? selectedCamId;

  Map<String, dynamic> get _camQuery =>
      (selectedCamId != null && selectedCamId!.isNotEmpty)
          ? {'cam': selectedCamId}
          : {};

  @override
  String get streamUrl {
    final base = DioClient().baseUrl ?? '';
    if (base.isEmpty) return '';
    if (selectedCamId != null && selectedCamId!.isNotEmpty) {
      return DioClient().withToken('$base/video_feed?cam=${Uri.encodeQueryComponent(selectedCamId!)}');
    }
    return DioClient().withToken('$base/video_feed');
  }

  Future<List<CameraInfoModel>> listCameras() async {
    final res = await DioClient().dio.get('/cameras');
    final list = res.data as List<dynamic>? ?? [];
    final cameras = list
        .map((e) => CameraInfoModel.fromJson(e as Map<String, dynamic>))
        .toList();
    if (cameras.isNotEmpty &&
        (selectedCamId == null ||
            !cameras.any((c) => c.id == selectedCamId))) {
      selectedCamId = cameras.first.id;
    }
    return cameras;
  }

  Future<Map<String, dynamic>> getGlobalInfo() async {
    final res = await DioClient().dio.get('/global');
    return (res.data as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> getServerSettings() async {
    final res = await DioClient().dio.get('/settings');
    return (res.data as Map<String, dynamic>?) ?? {};
  }

  @override
  Future<StatusModel> getStatus() async {
    final res =
        await DioClient().dio.get('/status', queryParameters: _camQuery);
    return StatusModel.fromJson(res.data as Map<String, dynamic>);
  }

  @override
  Future<void> joystick(double x, double y) async {
    await DioClient().dio.get(
      '/joystick',
      queryParameters: {
        ..._camQuery,
        'x': x.toStringAsFixed(3),
        'y': y.toStringAsFixed(3),
      },
    );
  }

  @override
  Future<void> stop() async {
    await DioClient().dio.get('/stop', queryParameters: _camQuery);
  }

  @override
  Future<double> setSpeed(double value) async {
    final res = await DioClient().dio.get(
      '/set_speed',
      queryParameters: {
        ..._camQuery,
        'value': value.toStringAsFixed(2),
      },
    );
    final data = res.data as Map<String, dynamic>? ?? {};
    return (data['speed'] as num?)?.toDouble() ?? value;
  }

  @override
  Future<double> zoomIn() async {
    final res =
        await DioClient().dio.get('/zoom_in', queryParameters: _camQuery);
    final data = res.data as Map<String, dynamic>? ?? {};
    return (data['zoom'] as num?)?.toDouble() ?? 1.0;
  }

  @override
  Future<double> zoomOut() async {
    final res =
        await DioClient().dio.get('/zoom_out', queryParameters: _camQuery);
    final data = res.data as Map<String, dynamic>? ?? {};
    return (data['zoom'] as num?)?.toDouble() ?? 1.0;
  }

  @override
  Future<double> zoomReset() async {
    final res =
        await DioClient().dio.get('/zoom_reset', queryParameters: _camQuery);
    final data = res.data as Map<String, dynamic>? ?? {};
    return (data['zoom'] as num?)?.toDouble() ?? 1.0;
  }

  @override
  Future<void> reconnect() async {
    await DioClient().dio.get('/reconnect', queryParameters: _camQuery);
  }
}
