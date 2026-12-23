# Reformer Logger (Flutter)

## Setup
1. `flutter create reformer_logger` in a normal folder (generates android/ ios/ ...).
2. Copy `lib/` and `pubspec.yaml` from this project over the generated ones.
3. `flutter pub get`
4. Edit `android/app/src/main/AndroidManifest.xml`:
   - add `xmlns:tools="http://schemas.android.com/tools"` to the `<manifest ...>` tag
   - inside `<manifest>` (before `<application>`) add:

```xml
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_SCAN"
    android:usesPermissionFlags="neverForLocation" tools:targetApi="s" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.WAKE_LOCK" />
<uses-permission android:name="android.permission.VIBRATE" />
<uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />

<queries>
    <intent><action android:name="android.intent.action.TTS_SERVICE" /></intent>
</queries>
```

   - inside `<application>` add:

```xml
<service
    android:name="com.pravera.flutter_foreground_task.service.ForegroundService"
    android:foregroundServiceType="connectedDevice"
    android:exported="false" />
```
5. `flutter run` on a real Android phone (BLE does not work on the emulator).
   Turn on "Simulator" in the Survey tab to test everything without the device.

## How a survey works
Reformer / chamber / direction are chosen once. Every trigger press is saved in the
current slot (door N, tube 1..4 counted from the RIGHT, then wall) and the app
moves to the next slot / next peep door by itself. Voice + vibration confirm each step.
"Quick scan" (top of the Survey tab) measures only one chosen tube per door.
