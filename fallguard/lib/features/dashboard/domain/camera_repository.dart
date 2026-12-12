import 'models/status_model.dart';

/// Hợp đồng Repository tương tác với Backend Camera & AI
abstract class CameraRepository {
  Future<StatusModel> getStatus();
  String get streamUrl;
  Future<void> joystick(double x, double y);
  Future<void> stop();
  Future<double> setSpeed(double value);
  Future<double> zoomIn();
  Future<double> zoomOut();
  Future<double> zoomReset();
  Future<void> reconnect();
}
