/// Model trạng thái và điều khiển IoT
class IotStateModel {
  final bool bathroomLight;
  final bool alarm;
  final bool autoMode;
  final bool esp32Online;
  final DateTime? lastSeen;
  final PowerSource powerSource;
  final int? batteryPercent;
  final NetworkType network;

  const IotStateModel({
    required this.bathroomLight,
    required this.alarm,
    required this.autoMode,
    required this.esp32Online,
    this.lastSeen,
    required this.powerSource,
    this.batteryPercent,
    required this.network,
  });

  factory IotStateModel.initial() => const IotStateModel(
        bathroomLight: false,
        alarm: false,
        autoMode: false,
        esp32Online: false,
        powerSource: PowerSource.mains,
        network: NetworkType.wifi,
      );

  factory IotStateModel.fromFirebaseJson(Map<dynamic, dynamic> json) {
    return IotStateModel(
      bathroomLight: json['bathroomLight'] as bool? ?? false,
      alarm: json['alarm'] as bool? ?? false,
      autoMode: json['autoMode'] as bool? ?? false,
      esp32Online: json['esp32Online'] as bool? ?? false,
      lastSeen: json['lastSeen'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['lastSeen'] as int)
          : null,
      powerSource: json['powerSource'] == 'ups' ? PowerSource.ups : PowerSource.mains,
      batteryPercent: json['batteryPercent'] as int?,
      network: json['network'] == '4g' ? NetworkType.g4 : NetworkType.wifi,
    );
  }
}

enum PowerSource {
  mains,
  ups,
}

extension PowerSourceExtension on PowerSource {
  String get label => this == PowerSource.mains ? 'Điện lưới' : 'UPS/Pin dự phòng';
}

enum NetworkType {
  wifi,
  g4,
}

extension NetworkTypeExtension on NetworkType {
  String get label => this == NetworkType.wifi ? 'Wi-Fi' : '4G';
}

class IotCommand {
  final String target;
  final String action;
  final String by;
  final DateTime ts;
  final IotCommandStatus status;

  const IotCommand({
    required this.target,
    required this.action,
    required this.by,
    required this.ts,
    required this.status,
  });
}

enum IotCommandStatus { pending, done, failed }

enum IotTarget {
  bathroomLight,
  alarm,
  autoMode,
}

extension IotTargetExtension on IotTarget {
  String get label {
    switch (this) {
      case IotTarget.bathroomLight:
        return 'Đèn nhà vệ sinh';
      case IotTarget.alarm:
        return 'Còi hú & Đèn chớp';
      case IotTarget.autoMode:
        return 'Chế độ tự động';
    }
  }

  String get firebaseKey {
    switch (this) {
      case IotTarget.bathroomLight:
        return 'bathroomLight';
      case IotTarget.alarm:
        return 'alarm';
      case IotTarget.autoMode:
        return 'autoMode';
    }
  }
}
