import 'models/iot_state_model.dart';

/// Hợp đồng Repository tương tác với phần cứng IoT (ESP32)
abstract class IotRepository {
  Stream<IotStateModel> watchState();
  Future<void> send(IotTarget target, String action);
  Stream<List<IotCommand>> watchCommandLog();
}
