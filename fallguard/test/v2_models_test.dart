import 'package:flutter_test/flutter_test.dart';
import 'package:canh_bao_te_nga/features/alerts/domain/models/alert_model.dart';
import 'package:canh_bao_te_nga/features/node/domain/node_status_model.dart';

void main() {
  group('NodeStatusModel (quy tắc mất kết nối v2)', () {
    final now = DateTime(2026, 12, 12, 10, 0, 0);

    test('Wi-Fi 10 s: còn kết nối trước 35 s, mất sau 35 s', () {
      NodeStatusModel at(int secAgo) => NodeStatusModel.fromFirebase(
            {'ts': now.subtract(Duration(seconds: secAgo)).millisecondsSinceEpoch, 'period_s': 10, 'net': 'wifi', 'via': 'direct'},
            {},
          );
      expect(at(34).isOnline(now), isTrue);
      expect(at(36).isOnline(now), isFalse);
      expect(at(5).routeLabel, 'Wi-Fi → Firebase');
    });

    test('4G 30 s: còn kết nối tới 75 s', () {
      final n = NodeStatusModel.fromFirebase(
        {'ts': now.subtract(const Duration(seconds: 70)).millisecondsSinceEpoch, 'period_s': 30, 'net': '4g', 'via': 'direct', 'battery': 55},
        {'state': 'offline'},
      );
      expect(n.isOnline(now), isTrue);
      expect(n.battery, 55);
      expect(n.routeLabel, '4G → Firebase');
      expect(n.serverSeesNode, isFalse);
    });

    test('Chưa có bản tin -> không kết nối', () {
      expect(NodeStatusModel.empty().isOnline(now), isFalse);
    });
  });

  group('AlertModel.fromFirebaseJson (cảnh báo v2)', () {
    test('Đọc timeline, ảnh 2 camera, số người', () {
      final a = AlertModel.fromFirebaseJson('boot1-3', {
        'created': 1765530000000,
        'kind': 'still',
        'impact': 'strong',
        'via': 'server',
        'persons': 1,
        'images': [
          {'file': 'a_cam1.jpg', 'cam': 'cam1'},
          {'file': 'a_cam2.jpg', 'cam': 'cam2'},
        ],
        'timeline': {
          'status': {'ts': 1765530030000, 'standing': false},
          'fall': {'ts': 1765530000000},
          'still': {'ts': 1765530010000},
        },
      });
      expect(a.id, 'boot1-3');
      expect(a.images, ['a_cam1.jpg', 'a_cam2.jpg']);
      expect(a.filename, 'a_cam1.jpg');
      expect(a.persons, 1);
      expect(a.timeline.map((s) => s.stage).toList(), ['fall', 'still', 'status']);
      expect(a.timeline.last.label, contains('CHƯA đứng dậy'));
      expect(a.summary, 'Bất động · Va đập mạnh');
      expect(a.acknowledged, isFalse);
    });

    test('Cảnh báo node gửi thẳng qua 4G, không ảnh', () {
      final a = AlertModel.fromFirebaseJson('x', {'created': 1, 'kind': 'moving', 'impact': 'light', 'via': '4g', 'acknowledged': true});
      expect(a.images, isEmpty);
      expect(a.acknowledged, isTrue);
      expect(a.summary, 'Còn cử động · Va đập nhẹ · gửi qua 4G');
    });
  });
}
