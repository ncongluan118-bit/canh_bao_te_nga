/// Model phản hồi từ /status
class StatusModel {
  final String? id;
  final String? name;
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
  final List<PersonModel> persons;
  final DateTime fetchedAt;

  const StatusModel({
    this.id,
    this.name,
    required this.online,
    required this.modelOk,
    required this.ptzOk,
    required this.zoom,
    required this.speed,
    this.fps,
    this.frameAgeMs,
    required this.personCount,
    required this.fallCount,
    this.suspectCount = 0,
    required this.persons,
    required this.fetchedAt,
  });

  factory StatusModel.fromJson(Map<String, dynamic> json) {
    return StatusModel(
      id: json['id']?.toString(),
      name: json['name']?.toString(),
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
      persons: (json['persons'] as List<dynamic>?)
              ?.map((p) => PersonModel.fromJson(p as Map<String, dynamic>))
              .toList() ??
          [],
      fetchedAt: DateTime.now(),
    );
  }

  SystemStatus get systemStatus {
    if (!online) return SystemStatus.disconnected;
    if (fallCount > 0) return SystemStatus.fallDetected;
    if (personCount == 0) return SystemStatus.noPerson;
    return SystemStatus.safe;
  }
}

enum SystemStatus {
  safe,
  fallDetected,
  disconnected,
  noPerson,
}

class PersonModel {
  final int id;
  final int? gid;
  final List<double> bbox;
  final bool fallen;
  final bool suspect;
  final double? suspectLeft;
  final double vel;
  final String posture;
  final double? aspectRatio;
  final double? torsoAngle;
  final double detConf;
  final List<KeypointModel> keypoints;

  const PersonModel({
    required this.id,
    this.gid,
    required this.bbox,
    required this.fallen,
    this.suspect = false,
    this.suspectLeft,
    this.vel = 0.0,
    required this.posture,
    this.aspectRatio,
    this.torsoAngle,
    required this.detConf,
    required this.keypoints,
  });

  factory PersonModel.fromJson(Map<String, dynamic> json) {
    return PersonModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      gid: (json['gid'] as num?)?.toInt(),
      bbox: (json['bbox'] as List<dynamic>?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          [0.0, 0.0, 0.0, 0.0],
      fallen: json['fallen'] as bool? ?? false,
      suspect: json['suspect'] as bool? ?? false,
      suspectLeft: (json['suspect_left'] as num?)?.toDouble(),
      vel: (json['vel'] as num?)?.toDouble() ?? 0.0,
      posture: json['posture'] as String? ?? 'Khong ro',
      aspectRatio: (json['aspect_ratio'] as num?)?.toDouble(),
      torsoAngle: (json['torso_angle'] as num?)?.toDouble(),
      detConf: (json['det_conf'] as num?)?.toDouble() ?? 0.0,
      keypoints: (json['keypoints'] as List<dynamic>?)
              ?.map((kp) {
                final list = kp as List<dynamic>;
                return KeypointModel(
                  x: (list[0] as num).toDouble(),
                  y: (list[1] as num).toDouble(),
                  conf: (list[2] as num).toDouble(),
                );
              })
              .toList() ??
          [],
    );
  }
}

class KeypointModel {
  final double x;
  final double y;
  final double conf;

  const KeypointModel({
    required this.x,
    required this.y,
    required this.conf,
  });
}
