import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:spacepad/models/display_data_model.dart';
import 'package:spacepad/services/led/qbic_led_driver.dart';
import 'package:spacepad/services/led/room_led_driver.dart';

class RoomLedService {
  RoomLedService({RoomLedDriver? driver, DateTime Function()? now})
      : _driver = driver,
        _now = now ?? DateTime.now;

  static final RoomLedService instance = RoomLedService();

  RoomLedDriver? _driver;
  bool _awaitingSettings = false;
  final DateTime Function() _now;
  Future<void> _queue = Future.value();
  RoomLedState? _applied;
  DateTime? _retryAt;
  int _revision = 0;
  bool _forcePending = false;

  String? get driverName => _driver?.name;
  bool get enabled => _driver != null && !_awaitingSettings;

  Future<void> initialise() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      if (QbicLedDriver.supportsModel(info.model)) {
        _driver = QbicLedDriver();
        // Don't try the default password before receiving this panel's settings.
        _awaitingSettings = true;
      }
    } on PlatformException catch (error) {
      debugPrint('Cannot identify room LED hardware: $error');
    } on MissingPluginException catch (error) {
      debugPrint('Room LED hardware detection is unavailable: $error');
    }
  }

  void configure(DisplayDataModel data) {
    final configured = _driver?.forDisplay(data);
    _awaitingSettings = false;
    if (identical(configured, _driver)) return;
    _driver = configured;
    _applied = null;
    _retryAt = null;
  }

  /// Serialize writes and discard superseded requests. Only accepted writes
  /// are deduplicated; failures can be retried after a bounded cooldown.
  Future<void> setState(RoomLedState state, {bool force = false}) {
    final revision = ++_revision;
    _forcePending = _forcePending || force;
    _queue = _queue.then((_) async {
      final driver = _driver;
      if (driver == null || !enabled || revision != _revision) return;
      final forceWrite = _forcePending;
      _forcePending = false;
      if (!forceWrite) {
        if (_applied == state) return;
        if (_retryAt != null && _now().isBefore(_retryAt!)) return;
      }
      try {
        await driver.setState(state);
        if (identical(driver, _driver)) {
          _applied = state;
          _retryAt = null;
        }
      } on Exception catch (error, stackTrace) {
        if (identical(driver, _driver)) {
          _applied = null;
          _retryAt = _now().add(const Duration(seconds: 30));
        }
        debugPrint('Room LED update failed: $error\n$stackTrace');
      }
    });
    return _queue;
  }
}
