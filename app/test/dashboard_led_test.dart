import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:spacepad/controllers/dashboard_controller.dart';
import 'package:spacepad/models/display_settings_model.dart';
import 'package:spacepad/models/event_model.dart';
import 'package:spacepad/models/event_status.dart';
import 'package:spacepad/services/led/room_led_driver.dart';
import 'package:spacepad/services/room_led_service.dart';

class DashboardLedDriver extends RoomLedDriver {
  @override
  String get name => 'recording';

  final states = <RoomLedState>[];

  @override
  Future<void> setState(RoomLedState state) async => states.add(state);
}

class LifecycleDashboardController extends DashboardController {
  LifecycleDashboardController(RoomLedService service)
      : super(roomLedService: service);

  // Isolate GetX teardown from authentication and network initialization.
  @override
  // ignore: must_call_super
  void onInit() {}
}

EventModel meeting({required int startMinutes, required int endMinutes}) {
  final now = DateTime.now();
  return EventModel(
    id: 'meeting',
    status: EventStatus.confirmed,
    summary: 'Meeting',
    start: now.add(Duration(minutes: startMinutes)),
    end: now.add(Duration(minutes: endMinutes)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DashboardLedDriver driver;
  late RoomLedService service;
  late DashboardController controller;

  setUp(() {
    driver = DashboardLedDriver();
    service = RoomLedService(driver: driver);
    controller = DashboardController(roomLedService: service);
  });

  tearDown(() {
    controller.onClose();
  });

  Future<void> tick() async {
    controller.updateTime();
    await Future<void>.delayed(Duration.zero);
  }

  test('stays off until loaded, then tracks available and reserved', () async {
    await tick();
    expect(driver.states, [RoomLedState.off]);
    controller.loading.value = false;
    await tick();
    controller.events.assignAll([meeting(startMinutes: -5, endMinutes: 30)]);
    await tick();
    expect(driver.states, [
      RoomLedState.off,
      RoomLedState.available,
      RoomLedState.reserved,
    ]);
  });

  test('amber follows the same transition priority as the screen', () async {
    controller.loading.value = false;
    controller.events.assignAll([meeting(startMinutes: -20, endMinutes: 30)]);
    await tick();
    expect(driver.states.last, RoomLedState.reserved);
    controller.events.assignAll([meeting(startMinutes: -20, endMinutes: 5)]);
    await tick();
    expect(driver.states.last, RoomLedState.attention);
    controller.events.clear();
    await tick();
    expect(driver.states.last, RoomLedState.available);
  });

  test('check-in is amber, stale data is off, recovery restores status',
      () async {
    controller.loading.value = false;
    controller.globalSettings.value = DisplaySettingsModel.fromJson({
      'check_in_enabled': true,
    });
    controller.events.assignAll([
      meeting(startMinutes: -1, endMinutes: 30)..checkInRequired = true,
    ]);
    await tick();
    controller.isDataStale.value = true;
    await tick();
    controller.isDataStale.value = false;
    controller.events.first.checkInRequired = false;
    await tick();
    expect(driver.states, [
      RoomLedState.attention,
      RoomLedState.off,
      RoomLedState.reserved,
    ]);
  });

  test('background turns off and resume reapplies the current color', () async {
    controller.loading.value = false;
    await tick();
    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
    await Future<void>.delayed(Duration.zero);
    await tick();
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    expect(driver.states, [
      RoomLedState.available,
      RoomLedState.off,
      RoomLedState.available,
      RoomLedState.available,
    ]);
  });

  testWidgets('one-second clock updates LEDs without another server poll',
      (tester) async {
    controller =
        DashboardController(roomLedService: RoomLedService(driver: driver));
    controller.loading.value = false;
    controller.initializeTimers();
    await tester.pump(const Duration(seconds: 1));
    expect(driver.states.last, RoomLedState.available);
    controller.events.assignAll([meeting(startMinutes: -1, endMinutes: 30)]);
    await tester.pump(const Duration(seconds: 1));
    expect(driver.states.last, RoomLedState.reserved);
    controller.onClose();
    await tester.pump();
    expect(driver.states.last, RoomLedState.off);
    await tester.pump(const Duration(seconds: 2));
    expect(driver.states.last, RoomLedState.off);
  });

  test('GetX removal turns LEDs off and late clock updates cannot relight',
      () async {
    Get.testMode = true;
    final lifecycleController = Get.put(LifecycleDashboardController(service));
    lifecycleController.loading.value = false;
    lifecycleController.updateTime();
    await Future<void>.delayed(Duration.zero);
    expect(driver.states.last, RoomLedState.available);
    await Get.delete<LifecycleDashboardController>();
    await Future<void>.delayed(Duration.zero);
    expect(driver.states.last, RoomLedState.off);
    lifecycleController.updateTime();
    await Future<void>.delayed(Duration.zero);
    expect(driver.states.last, RoomLedState.off);
    Get.reset();
  });
}
