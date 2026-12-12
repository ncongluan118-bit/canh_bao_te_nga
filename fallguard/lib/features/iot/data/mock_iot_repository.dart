import 'dart:async';
import 'dart:math';
import '../domain/iot_repository.dart';
import '../domain/models/iot_state_model.dart';
import '../../../core/errors/app_exception.dart';

/// Bản Mock của IotRepository với trạng thái độc lập theo từng tài khoản người dùng
class MockIotRepository implements IotRepository {
  static final MockIotRepository _instance = MockIotRepository._internal();
  factory MockIotRepository() => _instance;
  MockIotRepository._internal() {
    _init();
  }

  final _random = Random();
  final _stateController = StreamController<IotStateModel>.broadcast();
  final _commandLogController = StreamController<List<IotCommand>>.broadcast();

  // Lưu trữ trạng thái và nhật ký lệnh độc lập theo từng userId
  final Map<String, IotStateModel> _userStates = {};
  final Map<String, List<IotCommand>> _userCommandLogs = {};
  String _currentUserId = 'default';

  IotStateModel get _state {
    return _userStates.putIfAbsent(
      _currentUserId,
      () => IotStateModel(
        bathroomLight: false,
        alarm: false,
        autoMode: true,
        esp32Online: true,
        lastSeen: DateTime.now(),
        powerSource: PowerSource.mains,
        batteryPercent: 96,
        network: NetworkType.wifi,
      ),
    );
  }

  set _state(IotStateModel val) {
    _userStates[_currentUserId] = val;
  }

  List<IotCommand> get _commandLog {
    return _userCommandLogs.putIfAbsent(_currentUserId, () => []);
  }

  /// Reset hoặc chuyển sang vùng điều khiển của tài khoản người dùng mới
  void resetForUser(String? userId) {
    _currentUserId = userId ?? 'guest_default';
    _userStates.putIfAbsent(
      _currentUserId,
      () => IotStateModel(
        bathroomLight: false,
        alarm: false,
        autoMode: true,
        esp32Online: true,
        lastSeen: DateTime.now(),
        powerSource: PowerSource.mains,
        batteryPercent: 96,
        network: NetworkType.wifi,
      ),
    );
    _userCommandLogs.putIfAbsent(_currentUserId, () => []);
    _stateController.add(_state);
    _commandLogController.add(List.from(_commandLog));
  }

  /// Xóa sạch trạng thái và nhật ký điều khiển IoT của người dùng khi đăng xuất
  void clearForUser(String userId) {
    _userStates.remove(userId);
    _userCommandLogs.remove(userId);
  }

  void _init() {
    Timer(const Duration(milliseconds: 100), () {
      _stateController.add(_state);
      _commandLogController.add(List.from(_commandLog));
    });
  }

  @override
  Stream<IotStateModel> watchState() => _stateController.stream;

  @override
  Future<void> send(IotTarget target, String action) async {
    // Giả lập độ trễ 500ms
    await Future.delayed(const Duration(milliseconds: 500));

    // Thỉnh thoảng (5%) giả lập lỗi để test xử lý lỗi
    if (_random.nextDouble() < 0.05) {
      _commandLog.insert(0, IotCommand(
        target: target.label,
        action: action == 'on' ? 'Bật' : 'Tắt',
        by: 'Người chăm sóc',
        ts: DateTime.now(),
        status: IotCommandStatus.failed,
      ));
      _commandLogController.add(List.from(_commandLog));
      throw const IotTimeoutException();
    }

    final on = action == 'on';
    _state = IotStateModel(
      bathroomLight: target == IotTarget.bathroomLight ? on : _state.bathroomLight,
      alarm: target == IotTarget.alarm ? on : _state.alarm,
      autoMode: target == IotTarget.autoMode ? on : _state.autoMode,
      esp32Online: _state.esp32Online,
      lastSeen: DateTime.now(),
      powerSource: _state.powerSource,
      batteryPercent: _state.batteryPercent,
      network: _state.network,
    );
    _stateController.add(_state);

    _commandLog.insert(0, IotCommand(
      target: target.label,
      action: action == 'on' ? 'Bật' : 'Tắt',
      by: 'Người chăm sóc',
      ts: DateTime.now(),
      status: IotCommandStatus.done,
    ));
    if (_commandLog.length > 20) _commandLog.removeLast();
    _commandLogController.add(List.from(_commandLog));
  }

  @override
  Stream<List<IotCommand>> watchCommandLog() => _commandLogController.stream;

  void dispose() {
    _stateController.close();
    _commandLogController.close();
  }
}
