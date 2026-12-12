/// Model thông tin camera từ endpoint /cameras của AI Server
class CameraInfoModel {
  final String id;
  final String name;
  final String ip;
  final String port;
  final String user;
  final String path;
  final bool onvifEnabled;
  final int onvifPort;
  final bool hasPassword;
  final bool online;
  final bool modelOk;
  final bool ptzOk;
  final double zoom;
  final double speed;
  final double? fps;
  final int? frameAgeMs;
  final int personCount;
  final int fallCount;
  final int suspectCount;

  const CameraInfoModel({
    required this.id,
    required this.name,
    required this.ip,
    required this.port,
    required this.user,
    required this.path,
    required this.onvifEnabled,
    required this.onvifPort,
    required this.hasPassword,
    required this.online,
    required this.modelOk,
    required this.ptzOk,
    required this.zoom,
    required this.speed,
    this.fps,
    this.frameAgeMs,
    required this.personCount,
    required this.fallCount,
    required this.suspectCount,
  });

  factory CameraInfoModel.fromJson(Map<String, dynamic> json) {
    return CameraInfoModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Camera',
      ip: json['ip']?.toString() ?? '',
      port: json['port']?.toString() ?? '554',
      user: json['user']?.toString() ?? 'admin',
      path: json['path']?.toString() ?? '/live/ch00_0',
      onvifEnabled: json['onvif_enabled'] as bool? ?? true,
      onvifPort: (json['onvif_port'] as num?)?.toInt() ?? 8899,
      hasPassword: json['has_password'] as bool? ?? false,
      online: json['online'] as bool? ?? false,
      modelOk: json['model_ok'] as bool? ?? false,
      ptzOk: json['ptz_ok'] as bool? ?? false,
      zoom: (json['zoom'] as num?)?.toDouble() ?? 1.0,
      speed: (json['speed'] as num?)?.toDouble() ?? 0.5,
      fps: (json['fps'] as num?)?.toDouble(),
      frameAgeMs: (json['frame_age_ms'] as num?)?.toInt(),
      personCount: (json['person_count'] as num?)?.toInt() ?? 0,
      fallCount: (json['fall_count'] as num?)?.toInt() ?? 0,
      suspectCount: (json['suspect_count'] as num?)?.toInt() ?? 0,
    );
  }
}
