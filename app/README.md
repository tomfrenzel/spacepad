# spacepad

A simple and fun meeting room occupancy display.

## Room status LEDs

The dashboard can mirror room status on a hardware LED through a pluggable
driver, selected at build time with `ROOM_LED_DRIVER`. LED control is disabled
by default (`none`).

### Qbic TD-1060 Slim

Build the Android APK with the Qbic driver enabled, then install it on the panel
and open the room dashboard:

```sh
fvm flutter build apk --dart-define=ROOM_LED_DRIVER=qbic
```

The standard release build requires your release keystore configuration in
`android/key.properties` (`keyAlias`, `keyPassword`, `storeFile` and
`storePassword`). To build a local test APK without a release keystore, explicitly
enable local signing:

```sh
fvm flutter build apk --dart-define=ROOM_LED_DRIVER=qbic --android-project-arg=localSigning=true
```

This still builds in release mode, but signs with this machine's Android debug
key. Do not publish this APK. It cannot update an app signed with a different
key; uninstalling the old app to install it removes the app's local settings.
Keep the same local key to install subsequent test builds as updates.
The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

The app signs in to the panel's local REST API at `http://localhost:8080` and
sets the color of each LED the API reports. No in-app configuration, manual
token entry or ADB port forwarding is needed.

The driver uses the default admin password (`12345678`). If the panel's password
has been changed, add `--dart-define=ROOM_LED_QBIC_PASSWORD=...` when building.
This embeds the password in the APK, so keep that build private.

The authentication and LED API flow is based on the
[PlaceOS Qbic driver](https://github.com/PlaceOS/drivers/blob/master/drivers/qbic/touch_panel.cr).

### Behavior

When a driver is enabled, the dashboard mirrors its existing status priority:
amber for transitioning (including an ending meeting) or check-in required,
otherwise red for reserved and green for available. It updates after each refresh
and on the one-second clock. It requests off on startup, loading, stale data,
backgrounding, room switching and controller removal (including logout), and
reapplies status on resume. The service serializes and deduplicates accepted
writes, coalesces pending changes, and waits 30 seconds before retrying a failed
write. A forced write bypasses that cooldown.

### Adding a device

Implement `RoomLedDriver` in `lib/services/led/`, then register its explicit
build-time name in `RoomLedService`. Keep vendor protocols in the driver, not
in the dashboard. Drivers receive `RoomLedState` RGB values and must throw when
their API rejects a write.

### Validation

```sh
fvm flutter test --no-test-assets test/room_led_service_test.dart test/dashboard_led_test.dart
```