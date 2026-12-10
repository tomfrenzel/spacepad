import 'package:flutter/foundation.dart';
import 'package:spacepad/services/led/qbic_led_driver.dart';
import 'package:spacepad/services/led/room_led_driver.dart';

class RoomLedService {
  RoomLedService({RoomLedDriver? driver, DateTime Function()? now})
      : _driver = driver,
        _now = now ?? DateTime.now;

  static final RoomLedService instance = _fromEnvironment();

  final RoomLedDriver? _driver;
  final DateTime Function() _now;
  Future<void> _queue = Future.value();
  RoomLedState? _applied;
  DateTime? _retryAt;
  int _revision = 0;
  bool _forcePending = false;

  bool get enabled => _driver != null;

  static RoomLedService _fromEnvironment() => RoomLedService.forDriverName(
      const String.fromEnvironment('ROOM_LED_DRIVER', defaultValue: 'none'));

  /// Register new device drivers here under an explicit build-time name.
  factory RoomLedService.forDriverName(String name) {
    switch (name) {
      case 'none':
        debugPrint('Room LEDs disabled: no hardware driver selected.');
        return RoomLedService();
      case 'qbic':
        if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
          debugPrint(
              'Room LEDs unsupported: the Qbic driver requires Android.');
          return RoomLedService();
        }
        debugPrint('Room LEDs: Qbic local REST driver enabled.');
        return RoomLedService(
          driver: QbicLedDriver(
            password: const String.fromEnvironment(
              'ROOM_LED_QBIC_PASSWORD',
              // Panel's default admin password.
              defaultValue: '12345678',
            ),
          ),
        );
      default:
        throw ArgumentError.value(
            name, 'ROOM_LED_DRIVER', 'Unknown LED driver');
    }
  }

  /// Serialize writes and discard superseded requests. Only accepted writes
  /// are deduplicated; failures can be retried after a bounded cooldown.
  Future<void> setState(RoomLedState state, {bool force = false}) {
    final revision = ++_revision;
    _forcePending = _forcePending || force;
    _queue = _queue.then((_) async {
      final driver = _driver;
      if (driver == null || revision != _revision) return;
      final forceWrite = _forcePending;
      _forcePending = false;
      if (!forceWrite) {
        if (_applied == state) return;
        if (_retryAt != null && _now().isBefore(_retryAt!)) return;
      }
      try {
        await driver.setState(state);
        _applied = state;
        _retryAt = null;
      } on Exception catch (error, stackTrace) {
        _applied = null;
        _retryAt = _now().add(const Duration(seconds: 30));
        debugPrint('Room LED update failed: $error\n$stackTrace');
      }
    });
    return _queue;
  }
}
