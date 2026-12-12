/// Model cảnh báo té ngã
class AlertModel {
  final String id;
  final String? camId;
  final String? camName;
  final DateTime time;
  final String? filename;
  final AlertType type;
  final bool acknowledged;
  final String? acknowledgedBy;
  final DateTime? acknowledgedAt;
  final bool falseAlarm;

  // Thiết kế v2 (cảnh báo do node ESP32-C3 phát hiện)
  final String? kind;            // moving | still
  final String? impact;          // none | light | strong
  final String? via;             // server | wifi | 4g | test
  final List<String> images;     // ảnh chụp các camera lúc té
  final int? persons;            // số người camera thấy lúc té
  final List<AlertStep> timeline;

  const AlertModel({
    required this.id,
    this.camId,
    this.camName,
    required this.time,
    this.filename,
    required this.type,
    required this.acknowledged,
    this.acknowledgedBy,
    this.acknowledgedAt,
    required this.falseAlarm,
    this.kind,
    this.impact,
    this.via,
    this.images = const [],
    this.persons,
    this.timeline = const [],
  });

  factory AlertModel.fromRestJson(Map<String, dynamic> json) {
    final filename = json['filename'] as String?;
    final rawId = json['id']?.toString() ?? '';
    final timeStr = json['time'] as String? ?? '';
    return AlertModel(
      id: filename ?? '${rawId}_$timeStr',
      camId: json['cam']?.toString(),
      camName: json['cam_name']?.toString(),
      time: DateTime.tryParse(timeStr) ?? DateTime.now(),
      filename: filename,
      type: AlertType.fall,
      acknowledged: false,
      falseAlarm: false,
    );
  }

  /// Cảnh báo v2 — cùng cấu trúc ở Firebase (system/alerts/<id>) và Server (/api/alerts).
  factory AlertModel.fromFirebaseJson(String id, Map<dynamic, dynamic> json) {
    final images = (json['images'] is List)
        ? (json['images'] as List)
            .map((e) => e is Map ? e['file']?.toString() : e?.toString())
            .whereType<String>()
            .toList()
        : <String>[];
    final steps = <AlertStep>[];
    final tl = json['timeline'];
    if (tl is Map) {
      tl.forEach((k, v) {
        if (v is Map) steps.add(AlertStep.fromMap(k.toString(), v));
      });
      steps.sort((a, b) => a.time.compareTo(b.time));
    }
    final created = json['created'] ?? json['time'];
    final ackAt = json['acknowledgedAt'];
    return AlertModel(
      id: id,
      time: created is num ? DateTime.fromMillisecondsSinceEpoch(created.toInt()) : DateTime.now(),
      filename: images.isNotEmpty ? images.first : null,
      type: AlertType.values.firstWhere(
        (t) => t.name == (json['type'] as String? ?? 'fall'),
        orElse: () => AlertType.fall,
      ),
      acknowledged: json['acknowledged'] as bool? ?? false,
      acknowledgedBy: json['acknowledgedBy'] as String?,
      acknowledgedAt: ackAt is num ? DateTime.fromMillisecondsSinceEpoch(ackAt.toInt()) : null,
      falseAlarm: json['falseAlarm'] as bool? ?? false,
      kind: json['kind']?.toString(),
      impact: json['impact']?.toString(),
      via: json['via']?.toString(),
      images: images,
      persons: (json['persons'] as num?)?.toInt(),
      timeline: steps,
    );
  }

  /// Mô tả ngắn: "Còn cử động · Va đập mạnh"
  String get summary {
    final parts = <String>[
      if (kind == 'still') 'Bất động' else if (kind == 'moving') 'Còn cử động',
      if (impact == 'strong') 'Va đập mạnh' else if (impact == 'light') 'Va đập nhẹ',
      if (via == '4g') 'gửi qua 4G' else if (via == 'wifi') 'node gửi trực tiếp',
    ];
    return parts.join(' · ');
  }

  AlertModel copyWith({
    bool? acknowledged,
    String? acknowledgedBy,
    DateTime? acknowledgedAt,
    bool? falseAlarm,
  }) {
    return AlertModel(
      id: id,
      camId: camId,
      camName: camName,
      time: time,
      filename: filename,
      type: type,
      acknowledged: acknowledged ?? this.acknowledged,
      acknowledgedBy: acknowledgedBy ?? this.acknowledgedBy,
      acknowledgedAt: acknowledgedAt ?? this.acknowledgedAt,
      falseAlarm: falseAlarm ?? this.falseAlarm,
      kind: kind,
      impact: impact,
      via: via,
      images: images,
      persons: persons,
      timeline: timeline,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'camId': camId,
      'camName': camName,
      'time': time.toIso8601String(),
      'filename': filename,
      'type': type.name,
      'acknowledged': acknowledged,
      'acknowledgedBy': acknowledgedBy,
      'acknowledgedAt': acknowledgedAt?.toIso8601String(),
      'falseAlarm': falseAlarm,
    };
  }

  factory AlertModel.fromLocalMap(Map<String, dynamic> map) {
    return AlertModel(
      id: map['id']?.toString() ?? '',
      camId: map['camId']?.toString(),
      camName: map['camName']?.toString(),
      time: DateTime.tryParse(map['time']?.toString() ?? '') ?? DateTime.now(),
      filename: map['filename']?.toString(),
      type: AlertType.values.firstWhere(
        (t) => t.name == (map['type']?.toString() ?? 'fall'),
        orElse: () => AlertType.fall,
      ),
      acknowledged: map['acknowledged'] as bool? ?? false,
      acknowledgedBy: map['acknowledgedBy']?.toString(),
      acknowledgedAt: map['acknowledgedAt'] != null
          ? DateTime.tryParse(map['acknowledgedAt'].toString())
          : null,
      falseAlarm: map['falseAlarm'] as bool? ?? false,
    );
  }

  String get statusLabel {
    if (falseAlarm) return 'Báo nhầm';
    if (acknowledged) return 'Đã xử lý';
    return 'Chưa xử lý';
  }
}

enum AlertType {
  fall,
  inactivity,
  sos,
}

extension AlertTypeExtension on AlertType {
  String get label {
    switch (this) {
      case AlertType.fall:
        return 'Té ngã';
      case AlertType.inactivity:
        return 'Nhắc vận động';
      case AlertType.sos:
        return 'SOS';
    }
  }
}

/// Một mốc trong dòng thời gian của cú té (fall → still → status).
class AlertStep {
  final String stage;
  final DateTime time;
  final bool? standing;

  const AlertStep({required this.stage, required this.time, this.standing});

  factory AlertStep.fromMap(String stage, Map<dynamic, dynamic> m) {
    final ts = m['ts'];
    return AlertStep(
      stage: stage,
      time: ts is num ? DateTime.fromMillisecondsSinceEpoch(ts.toInt()) : DateTime.now(),
      standing: m['standing'] as bool?,
    );
  }

  String get label {
    switch (stage) {
      case 'fall':
        return 'Phát hiện té ngã';
      case 'still':
        return 'Bất động sau té (10 giây)';
      case 'status':
        return standing == true ? 'Sau 30 giây: đã đứng dậy' : 'Sau 30 giây: CHƯA đứng dậy';
      default:
        return stage;
    }
  }
}
