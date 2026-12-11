# CampusFlow — Lift Monitoring

CampusFlow is a mobile lift-monitoring app for the CHRIST University Central Block. The presentation build focuses on camera-based floor/direction tracking and the estimated number of people visible inside Lift 1.

## What is included

- **Overview:** Supabase Realtime status, freshness labels, a live camera preview, and Lift 1's cabin count.
- **Floor tracking:** a larger camera preview, ML Kit OCR for a visible floor marker (`-1` for Basement, `0` for Ground, or `1` through `10`), and direction inferred from successive floor changes. Two matching reads are required before accepting a floor; the direction becomes Idle after the floor remains unchanged.
- **Cabin count:** on-device YOLO person detection for Lift 1. The camera button switches between rear and front cameras when the device offers both.
- **Supabase:** `lift_status` and `lift_floor_queues` only. Both are configured for Realtime and use Row Level Security.

The video is processed locally and is never uploaded. Supabase receives only Lift 1's floor, direction, aggregate count, and update time. The count is an estimate of people the model can see. People completely hidden behind others, unusual lighting, small/blurred bodies, mirrors, and camera angles can cause missed or duplicate detections. It is not a safety system and does not control a lift.

## Project structure

```text
lib/
  core/supabase_config.dart       Supabase project URL and publishable key
  models/lift_models.dart         Lift data types and floor OCR parsing
  screens/campusflow_shell.dart   Overview, floor tracking and cabin count UI
  services/camera_monitor_service.dart  Camera, OCR, YOLO and telemetry publishing
  services/lift_repository.dart  Supabase lift reads and camera telemetry updates
  main.dart                       App theme and startup
assets/
  icons/campusflow_lift.png       CampusFlow launcher icon source
  models/yolov8n_float16.tflite   On-device COCO object detection model
  models/coco_labels.txt          Model labels
supabase/schema.sql               Reproducible lift-only table and policy setup
test/lift_models_test.dart        Floor-label and OCR parser tests
```

## Run on Android

1. Install Flutter, Android Studio, and Android SDK 37 or the SDK required by the current Flutter plugins. Use a real Android phone for the camera test; an emulator may not have a usable camera.
2. Open this folder in Android Studio or open a terminal in this project directory.
3. Fetch Flutter packages:

   ```powershell
   flutter pub get
   ```

4. Generate the Android/iOS launcher icons:

   ```powershell
   dart run flutter_launcher_icons
   ```

5. Connect the phone over USB, enable USB debugging, accept the device prompt, then run:

   ```powershell
   flutter devices
   flutter run
   ```

6. Allow the camera permission prompt. CampusFlow starts the rear camera when opened, displays its preview, and releases the camera when the app is paused or closed. Use the camera-switch control to change front/rear cameras and **Pause** to stop it manually. If permission was previously denied, enable Camera in Android Settings → Apps → CampusFlow → Permissions, then tap Retry in the app.

To build a debug APK:

```powershell
flutter build apk --debug
```

## Test and inspect

```powershell
flutter analyze
flutter test
```

The tests cover floor names and the OCR parser, not camera accuracy. For the paper demo, hold one large, high-contrast floor label steady in the camera view (for example `0`, `-1`, or `4`) and keep it clear of other text. Check **Floor tracking** for the OCR result, floor and direction, and **Cabin count** for the detected people. In Supabase Table Editor, `lift_status` should update the `lift_1` row; the app's Realtime view should reflect it. Place visible people in the camera view to inspect the cabin estimate. The camera must be pointed into the cabin; it cannot count people outside the view.

## Supabase database

The connected project URL and client publishable key are in `lib/core/supabase_config.dart`. Publishable keys can be included in a client app only when RLS is enabled and the role has minimal permissions. Never place a Supabase `service_role` or secret key in Flutter.

The project schema contains:

| Table | Rows | Purpose |
| --- | ---: | --- |
| `lift_status` | 6 | Lift floor, direction, cabin count, source and updated time; the mobile app currently updates Lift 1 |
| `lift_floor_queues` | 12 | Existing Up and Down waiting count table; kept in Supabase but not shown or queried by this presentation build |

Both tables remain in Supabase with RLS. This app reads and updates only `lift_status`; it does not delete or modify the queue table. Clients can update only the intended telemetry columns on demo-source rows; inserts, deletes and changing source are not allowed to the mobile client. The SQL file is for rebuilding the schema in a new project; it does not remove existing rows.

For production cameras or sensors, send data through a trusted server/Edge Function that authenticates each device. Do not expand public client permissions to allow devices to change `source` to `camera` or `sensor`.

## Model and attribution

Person detection uses a community YOLOv8n TensorFlow Lite float16 export with the COCO label set. The model file is from [SpotLab/YOLOv8Detection on Hugging Face](https://huggingface.co/SpotLab/YOLOv8Detection); its repository lists the OpenRAIL license. The app uses the `person` class only. This general-purpose model has not been specifically trained or validated for CHRIST lift cabins, and the project should collect representative cabin footage and evaluate/tune it before claiming measured accuracy. The `flutter_vision` runtime is documented at [pub.dev](https://pub.dev/packages/flutter_vision). OCR is provided by Google ML Kit Text Recognition.

## Known boundaries

- A phone camera is only a prototype data source. It does not automatically know the real lift's floor unless the floor indicator/marker is visible.
- Only Lift 1 has a camera feed in this demo. The other five lifts are listed but do not have connected data feeds.
- The camera estimates visible people; hidden or heavily occluded people may be missed. Increasing preview size/resolution does not guarantee detection at a particular distance.
- OCR must see a clear marker; arbitrary handwriting and glare may not be read reliably.
- The prototype is intended for Android/iOS phones. Desktop builds show the dashboard but do not start this mobile camera pipeline.


## Cabin visibility and Android distribution

YOLO locates each passenger before the base ML Kit pose detector checks their crop.
At least seven of twelve shoulder, elbow, wrist, hip, knee and ankle landmarks must
fall inside the crop with a score of 0.7 or higher. This estimates visibility.
Rear views and crowded cabins need testing on the deployment phone.

For Google Play, set storeFile, storePassword, keyAlias and keyPassword in
android/key.properties for your upload keystore, then run
`flutter build appbundle --release`. Without those settings the release build
uses the local debug key for device testing. For direct installation use
`flutter build apk --release --split-per-abi` and select the APK for the phone.
