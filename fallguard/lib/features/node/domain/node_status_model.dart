/// Trạng thái node cảm biến ESP32-C3 (đọc từ system/node/status + system/node/link).
class NodeStatusModel {
  final int? battery;          // %; null khi node chưa báo (bỏ qua 2 lần đầu sau khi bật nguồn)
  final int? rssi;             // dBm
  final String net;            // wifi | 4g
  final String via;            // server | direct
  final DateTime? lastUpdate;  // thời điểm bản tin gần nhất
  final int periodSeconds;     // chu kỳ gửi của đường hiện tại (10 s Wi-Fi, 30 s 4G)
  final bool serverSeesNode;   // góc nhìn của Server (system/node/link)
  final bool hasServerLink;

  const NodeStatusModel({
    this.battery,
    this.rssi,
    this.net = 'wifi',
    this.via = 'server',
    this.lastUpdate,
    this.periodSeconds = 10,
    this.serverSeesNode = false,
    this.hasServerLink = false,
  });

  factory NodeStatusModel.empty() => const NodeStatusModel();

  factory NodeStatusModel.fromFirebase(Map<dynamic, dynamic> status, Map<dynamic, dynamic> link) {
    final ts = status['ts'];
    return NodeStatusModel(
      battery: (status['battery'] as num?)?.toInt(),
      rssi: (status['rssi'] as num?)?.toInt(),
      net: status['net']?.toString() ?? 'wifi',
      via: status['via']?.toString() ?? 'server',
      lastUpdate: ts is num ? DateTime.fromMillisecondsSinceEpoch(ts.toInt()) : null,
      periodSeconds: (status['period_s'] as num?)?.toInt() ?? 10,
      serverSeesNode: link['state'] == 'online',
      hasServerLink: link.isNotEmpty,
    );
  }

  /// Node còn kết nối nếu chưa quá 2 chu kỳ gửi + 15 giây mà không có bản tin mới.
  bool isOnline([DateTime? now]) {
    final t = lastUpdate;
    if (t == null) return false;
    final limit = Duration(seconds: 2 * periodSeconds + 15);
    return (now ?? DateTime.now()).difference(t) < limit;
  }

  String get routeLabel {
    if (via == 'server') return 'Wi-Fi → Server';
    return net == '4g' ? '4G → Firebase' : 'Wi-Fi → Firebase';
  }
}
