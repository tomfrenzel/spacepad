# Spacepad

## Room status LEDs

The Android app automatically controls the LEDs on Qbic TD-1050 and TD-1060
panels via `http://localhost:8080`. Other devices do not contact the LED API.
The panel admin password defaults to `12345678`. To override it, open
**Configure display → Qbic status LEDs** in the web dashboard. Save an empty
field to restore the default. Changes apply on the next display refresh.

## Build

Run `fvm flutter build apk` for a release signed with your configured keystore.
For local testing without a release key, use
`fvm flutter build apk --android-project-arg=localSigning=true`.
The locally signed APK cannot update an installation signed with another key.
