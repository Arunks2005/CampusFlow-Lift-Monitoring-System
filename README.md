# CampusFlow — Lift Monitoring

CampusFlow is a mobile lift-monitoring app for the CHRIST University Central Block. It shows the latest floor, movement direction and cabin people count for six lifts, plus Up/Down waiting counts by floor.

## What is included

- **Overview:** Supabase Realtime status for all six lifts, freshness labels, and a visible camera preview.
- **Lifts:** floor, Up/Down/Idle direction, people inside, updated time, and demo controls for Lifts 2–6.
- **Queues:** separate Up and Down counts for Basement through 10th floor. Values can be adjusted for a demo.
- **Cabin count:** on-device YOLO person detection for Lift 1 and the live camera preview. Switch between the phone's front and rear camera with the camera-switch control; the selected lens supplies both detection and floor OCR.
- **Floor marker reading:** on-device OCR reads a visible floor marker or paper label (`B`/`Basement`, `G`/`Ground`, or a floor number). Two matching reads are required before accepting a floor. Direction is inferred from successive floor changes; it becomes Idle after the reading stays unchanged.
- **Supabase:** `lift_status` and `lift_floor_queues` only. Both are configured for Realtime and use Row Level Security.

The video is processed locally and is never uploaded. Supabase receives only Lift 1's floor (when OCR reads it), direction, aggregate count, and update time; the count can update even while a floor marker is not readable. The count is an estimate of people the model can see. People completely hidden behind others, unusual lighting, small/blurred bodies, mirrors, and camera angles can cause missed or duplicate detections. It is not a safety system and does not control a lift.

## Project structure

```text
lib/
  core/supabase_config.dart       Supabase project URL and publishable key
  models/lift_models.dart         Lift/queue data types and floor OCR parsing
  screens/campusflow_shell.dart   Navigation, dashboard and camera preview UI
  services/camera_monitor_service.dart  Camera, OCR, YOLO and telemetry publishing
  services/lift_repository.dart  Supabase reads, realtime streams and demo updates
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

6. Allow the camera permission prompt. CampusFlow starts the rear camera when opened, displays its live preview, and releases the camera when the app is paused or closed. Tap the camera-switch control in the preview to toggle between the front and rear lens; only one lens can be active at a time. Both YOLO person detection and ML Kit floor-label OCR use the selected lens. Use the **Pause** control to stop the camera manually. If permission was previously denied, enable Camera in Android Settings → Apps → CampusFlow → Permissions, then tap Retry in the app.

To build a debug APK:

```powershell
flutter build apk --debug
```

## Test and inspect

```powershell
flutter analyze
flutter test
```

The tests cover floor names and the OCR parser, not camera accuracy. For the paper demo, hold one large, high-contrast floor label steady in the camera view (for example `G`, `Basement`, or `4`) and keep it clear of other text. Check **Lifts → Lift 1** for the floor and count. In Supabase Table Editor, `lift_status` should update the `lift_1` row; the app's Realtime cards should reflect it. Place visible people in the camera view to inspect the cabin estimate. The camera must be pointed into the cabin; it cannot count people outside the view.

## Supabase database

The connected project URL and client publishable key are in `lib/core/supabase_config.dart`. Publishable keys can be included in a client app only when RLS is enabled and the role has minimal permissions. Never place a Supabase `service_role` or secret key in Flutter.

The active database has:

| Table | Rows | Purpose |
| --- | ---: | --- |
| `lift_status` | 6 | Lift floor, direction, cabin count, source and updated time |
| `lift_floor_queues` | 12 | Up and Down waiting count per floor, Basement (-1) to 10 |

Both tables have RLS. Unauthenticated and authenticated clients can read active lift status and floor queues. Clients can update only the intended telemetry columns on demo-source rows; inserts, deletes and changing source are not allowed to the mobile client. The SQL file is for rebuilding the schema in a new project; it does not remove existing rows.

For production cameras or sensors, send data through a trusted server/Edge Function that authenticates each device. Do not expand public client permissions to allow devices to change `source` to `camera` or `sensor`.

## Model and attribution

Person detection uses a community YOLOv8n TensorFlow Lite float16 export with the COCO label set. The model file is from [SpotLab/YOLOv8Detection on Hugging Face](https://huggingface.co/SpotLab/YOLOv8Detection); its repository lists the OpenRAIL license. The app uses the `person` class only. This general-purpose model has not been specifically trained or validated for CHRIST lift cabins, and the project should collect representative cabin footage and evaluate/tune it before claiming measured accuracy. The `flutter_vision` runtime is documented at [pub.dev](https://pub.dev/packages/flutter_vision). OCR is provided by Google ML Kit Text Recognition.

## Known boundaries

- A phone camera is only a prototype data source. It does not automatically know the real lift's floor unless the floor indicator/marker is visible.
- Lift 1 is camera-driven in this demo. Lifts 2–6 are manual demo records until their data source is connected.
- Queue counts are manual demo values. Direction of travel for people in a shared queue cannot be inferred from appearance alone.
- OCR must see a clear marker; arbitrary handwriting and glare may not be read reliably.
- The prototype is intended for Android/iOS phones. Desktop builds show the dashboard but do not start this mobile camera pipeline.
