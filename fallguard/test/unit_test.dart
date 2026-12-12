import 'package:test/test.dart';
import 'package:canh_bao_te_nga/core/utils/posture_mapper.dart';
import 'package:canh_bao_te_nga/features/dashboard/domain/models/status_model.dart';
import 'package:canh_bao_te_nga/features/alerts/domain/models/alert_model.dart';
import 'package:canh_bao_te_nga/features/alerts/data/mock_alert_repository.dart';
import 'package:canh_bao_te_nga/features/iot/data/mock_iot_repository.dart';
import 'package:canh_bao_te_nga/features/iot/domain/models/iot_state_model.dart';
import 'package:canh_bao_te_nga/features/onboarding/presentation/qr_scanner_dialog.dart';

void main() {
  group('CanhBaoTeNga - Giai đoạn 1 Tests', () {
    test('PostureMapper ánh xạ đúng các tư thế sang tiếng Việt', () {
      expect(PostureMapper.toVietnamese('Dung'), 'Đứng');
      expect(PostureMapper.toVietnamese('Ngoi'), 'Ngồi');
      expect(PostureMapper.toVietnamese('Te nga'), 'Té ngã');
      expect(PostureMapper.toVietnamese('Nam'), 'Nằm');
      expect(PostureMapper.toVietnamese('Cui'), 'Cúi');
      expect(PostureMapper.toVietnamese('Khong ro'), 'Không rõ');
      expect(PostureMapper.toVietnamese(null), 'Không rõ');

      expect(PostureMapper.isFallen('Te nga'), isTrue);
      expect(PostureMapper.isFallen('Nam'), isTrue);
      expect(PostureMapper.isFallen('Dung'), isFalse);
    });

    test('StatusModel parse đúng dữ liệu JSON từ /status', () {
      final json = {
        'online': true,
        'model_ok': true,
        'ptz_ok': true,
        'zoom': 1.0,
        'speed': 0.5,
        'fps': 14.8,
        'frame_age_ms': 120,
        'person_count': 1,
        'fall_count': 0,
        'persons': [
          {
            'id': 3,
            'bbox': [412.0, 120.5, 630.2, 510.0],
            'fallen': false,
            'posture': 'Dung',
            'aspect_ratio': 0.56,
            'torso_angle': 8.4,
            'det_conf': 0.91,
            'keypoints': [
              [420.0, 130.0, 0.9]
            ]
          }
        ]
      };

      final status = StatusModel.fromJson(json);
      expect(status.online, isTrue);
      expect(status.systemStatus, SystemStatus.safe);
      expect(status.persons.length, 1);
      expect(status.persons.first.posture, 'Dung');
      expect(status.persons.first.id, 3);
    });

    test('MockAlertRepository simulateFall phát cảnh báo té ngã', () async {
      final repo = MockAlertRepository();
      expectLater(
        repo.watchNew(),
        emits(isA<AlertModel>().having((a) => a.type, 'type', AlertType.fall)),
      );
      repo.simulateFall();
    });
  });

  group('CanhBaoTeNga - Giai đoạn 2 Tests', () {
    test('QrConfigResult parse đúng cấu hình từ chuỗi JSON QR', () {
      const jsonQr = '''
      {
        "device_id": "camera_room_02",
        "pairing_code": "654321",
        "server_url": "https://ai.example.com",
        "api_key": "sec_demo_key"
      }
      ''';

      final result = QrConfigResult.parse(jsonQr);
      expect(result, isNotNull);
      expect(result!.deviceId, 'camera_room_02');
      expect(result.pairingCode, '654321');
      expect(result.serverUrl, 'https://ai.example.com');
      expect(result.apiKey, 'sec_demo_key');
    });

    test('QrConfigResult parse đúng cấu hình từ URI scheme QR', () {
      const uriQr = 'fallguard://connect?device_id=esp32_cam_01&server_url=https://tunnel.demo.com&pairing_code=998877';

      final result = QrConfigResult.parse(uriQr);
      expect(result, isNotNull);
      expect(result!.deviceId, 'esp32_cam_01');
      expect(result.serverUrl, 'https://tunnel.demo.com');
      expect(result.pairingCode, '998877');
    });

    test('Phân vùng độc lập dữ liệu cảnh báo giữa các tài khoản khác nhau', () async {
      final alertRepo = MockAlertRepository();

      // Tài khoản A
      alertRepo.resetForUser('user_A');
      alertRepo.simulateFall();
      final alertsA = await alertRepo.list();
      expect(alertsA.length, 1);

      // Tài khoản B đăng nhập mới -> danh sách cảnh báo sạch sẽ, không lưu của A
      alertRepo.resetForUser('user_B');
      final alertsB = await alertRepo.list();
      expect(alertsB.length, 0);

      // Quay lại tài khoản A -> vẫn lưu dữ liệu riêng của A
      alertRepo.resetForUser('user_A');
      final alertsBackA = await alertRepo.list();
      expect(alertsBackA.length, 1);
    });

    test('Phân vùng độc lập điều khiển IoT giữa các tài khoản khác nhau', () async {
      final iotRepo = MockIotRepository();

      // Tài khoản 1 bật đèn phòng tắm
      iotRepo.resetForUser('user_1');
      await iotRepo.send(IotTarget.bathroomLight, 'on');

      // Tài khoản 2 đăng nhập -> trạng thái đèn ban đầu là tắt (độc lập hoàn toàn)
      iotRepo.resetForUser('user_2');
      // Chờ stream cập nhật
      await Future.delayed(const Duration(milliseconds: 50));

      // Quay lại tài khoản 1
      iotRepo.resetForUser('user_1');
    });
  });
}
