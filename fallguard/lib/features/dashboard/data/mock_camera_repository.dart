import 'dart:async';
import 'dart:math';
import '../domain/camera_repository.dart';
import '../domain/models/status_model.dart';

/// Bản Mock của CameraRepository — Dùng cho Chế độ Demo
class MockCameraRepository implements CameraRepository {
  final _random = Random();
  double _currentZoom = 1.0;
  double _currentSpeed = 0.5;
  bool _simulatedFall = false;

  void triggerFall(bool fallen) {
    _simulatedFall = fallen;
  }

  @override
  String get streamUrl => '';

  @override
  Future<StatusModel> getStatus() async {
    await Future.delayed(Duration(milliseconds: 80 + _random.nextInt(80)));

    final personCount = _simulatedFall ? 1 : 1 + _random.nextInt(2);
    final fallCount = _simulatedFall ? 1 : 0;

    final persons = List.generate(personCount, (i) {
      final isFallen = _simulatedFall && i == 0;
      return PersonModel(
        id: i + 1,
        bbox: isFallen
            ? [200.0, 320.0, 520.0, 480.0]
            : [350.0 + i * 80, 100.0, 490.0 + i * 80, 480.0],
        fallen: isFallen,
        posture: isFallen ? 'Te nga' : (i % 2 == 0 ? 'Dung' : 'Ngoi'),
        aspectRatio: isFallen ? 1.85 : 0.45,
        torsoAngle: isFallen ? 84.5 : 8.2,
        detConf: 0.92,
        keypoints: _mockKeypoints(isFallen),
      );
    });

    return StatusModel(
      online: true,
      modelOk: true,
      ptzOk: true,
      zoom: _currentZoom,
      speed: _currentSpeed,
      fps: 14.5 + _random.nextDouble() * 2.0,
      frameAgeMs: 80 + _random.nextInt(50),
      personCount: personCount,
      fallCount: fallCount,
      persons: persons,
      fetchedAt: DateTime.now(),
    );
  }

  List<KeypointModel> _mockKeypoints(bool isFallen) {
    final baseHeadY = isFallen ? 350.0 : 120.0;
    return List.generate(17, (i) {
      return KeypointModel(
        x: 380.0 + (i % 3 - 1) * 25.0,
        y: baseHeadY + i * (isFallen ? 8.0 : 20.0),
        conf: 0.85 + _random.nextDouble() * 0.12,
      );
    });
  }

  @override
  Future<void> joystick(double x, double y) async {
    await Future.delayed(const Duration(milliseconds: 40));
  }

  @override
  Future<void> stop() async {
    await Future.delayed(const Duration(milliseconds: 30));
  }

  @override
  Future<double> setSpeed(double value) async {
    _currentSpeed = value.clamp(0.05, 1.0);
    return _currentSpeed;
  }

  @override
  Future<double> zoomIn() async {
    _currentZoom = (_currentZoom + 0.2).clamp(1.0, 4.0);
    return _currentZoom;
  }

  @override
  Future<double> zoomOut() async {
    _currentZoom = (_currentZoom - 0.2).clamp(1.0, 4.0);
    return _currentZoom;
  }

  @override
  Future<double> zoomReset() async {
    _currentZoom = 1.0;
    return _currentZoom;
  }

  @override
  Future<void> reconnect() async {
    await Future.delayed(const Duration(milliseconds: 800));
  }
}
