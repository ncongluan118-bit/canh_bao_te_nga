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

  factory AlertModel.fromFirebaseJson(String id, Map<dynamic, dynamic> json) {
    return AlertModel(
      id: id,
      time: DateTime.fromMillisecondsSinceEpoch(json['time'] as int? ?? 0),
      filename: json['imageUrl'] as String?,
      type: AlertType.values.firstWhere(
        (t) => t.name == (json['type'] as String? ?? 'fall'),
        orElse: () => AlertType.fall,
      ),
      acknowledged: json['acknowledged'] as bool? ?? false,
      acknowledgedBy: json['acknowledgedBy'] as String?,
      acknowledgedAt: json['acknowledgedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['acknowledgedAt'] as int)
          : null,
      falseAlarm: json['falseAlarm'] as bool? ?? false,
    );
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
