import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:spacepad/controllers/dashboard_controller.dart';
import 'package:spacepad/models/display_model.dart';
import 'package:spacepad/models/display_settings_model.dart';
import 'package:spacepad/models/event_model.dart';
import 'package:spacepad/models/event_status.dart';
import 'package:spacepad/pages/dashboard_page.dart';

class TestDashboardController extends DashboardController {
  bool longPressStarted = false;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  void startLongPressTimer() {
    longPressStarted = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  for (final mode in ['none', 'side_panel', 'inline', 'full_panel']) {
    testWidgets('room header matches meeting title and places actions right in $mode',
        (tester) async {
      tester.view.physicalSize = const Size(1024, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(Get.reset);

      final settings = DisplaySettingsModel.fromJson({'timeline_widget_mode': mode});
      final controller = TestDashboardController()
        ..globalSettings.value = settings
        ..globalDisplay = DisplayModel(id: '1', name: 'Conference Room', settings: settings)
        ..loading.value = false;
      final now = DateTime.now();
      controller.events.add(EventModel(
        id: '1',
        status: EventStatus.confirmed,
        summary: 'Weekly Meeting',
        start: now.subtract(const Duration(minutes: 5)),
        end: now.add(const Duration(hours: 2)),
      ));
      Get.put<DashboardController>(controller);
      await tester.pumpWidget(const GetMaterialApp(home: DashboardPage()));
      await tester.pump();

      final room = find.text('Conference Room');
      final meeting = find.text('Weekly Meeting').first;
      final refresh = find.byIcon(Icons.refresh);
      final switchRoom = find.byIcon(Icons.logout);
      expect(tester.widget<Text>(room).style!.fontSize,
          tester.widget<Text>(meeting).style!.fontSize);
      expect(tester.getTopLeft(refresh).dx, greaterThan(tester.getBottomRight(room).dx));
      expect(tester.getTopLeft(switchRoom).dx, greaterThan(tester.getTopLeft(refresh).dx));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('long room names fit alongside stale and hidden admin controls', (tester) async {
    tester.view.physicalSize = const Size(1024, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(Get.reset);
    final settings = DisplaySettingsModel.fromJson({
      'timeline_widget_mode': 'full_panel',
      'hide_admin_actions': true,
    });
    final controller = TestDashboardController()
      ..globalSettings.value = settings
      ..globalDisplay = DisplayModel(
        id: '1',
        name: 'A very long room name that should not overlap the clock or buttons',
        settings: settings,
      )
      ..loading.value = false
      ..isDataStale.value = true;
    Get.put<DashboardController>(controller);
    await tester.pumpWidget(const GetMaterialApp(home: DashboardPage()));
    await tester.pump();

    final room = find.text(controller.roomName);
    expect(tester.widget<Text>(room).overflow, TextOverflow.ellipsis);
    expect(find.byIcon(Icons.logout), findsNothing);
    await tester.longPress(room);
    expect(controller.longPressStarted, isTrue);
    controller.showAdminActionsTemporarily.value = true;
    await tester.pump();
    expect(tester.getTopLeft(find.byIcon(Icons.logout)).dx,
        greaterThan(tester.getBottomRight(room).dx));
    expect(tester.takeException(), isNull);
  });
}
