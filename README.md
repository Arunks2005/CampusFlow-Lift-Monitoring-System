# CampusFlow — Lift Monitoring

CampusFlow is a mobile application for viewing lift status at CHRIST University, Central Block. It brings together floor location, movement direction and visible cabin occupancy in one clear dashboard.

## App screens

- **Overview:** latest floor and direction for active lifts, reading freshness, and Lift 1's cabin count.
- **Floor tracking:** a live camera preview with on-device ML Kit text recognition. The app accepts only one numeric marker from `-1` to `10`; `-1` is Basement and `0` is Ground floor. Two matching reads confirm a floor. Direction is inferred when the confirmed floor changes; an unchanged floor is eventually marked Idle.
- **Cabin count:** on-device YOLO person detection followed by a pose visibility check. The app displays a smoothed estimate of visible people in Lift 1. The camera control can switch between front and rear cameras when both are available.

The app subscribes to Supabase Realtime for lift status. If the live feed fails, the screen shows a connection message and a Retry button. The camera preview displays the active camera and its status. Video frames stay on the phone; only floor, direction, aggregate people count and update time are sent to Supabase.

## Project layout

```text
lib/
  core/supabase_config.dart            Supabase URL and publishable key
  models/lift_models.dart              Lift models, floor labels and numeric parser
  screens/campusflow_shell.dart        Overview, floor tracking and cabin count UI
  services/camera_monitor_service.dart Camera, OCR, YOLO and telemetry publishing
  services/cabin_visibility.dart       Pose-based visibility filter for detections
  services/lift_repository.dart       Supabase live reads and Lift 1 updates
  main.dart                            Startup, app identity and theme
assets/
  icons/campusflow_lift.png            Launcher icon source
  models/yolov8n_float16.tflite        On-device COCO object-detection model
  models/coco_labels.txt               Model labels
supabase/schema.sql                    Lift-only schema and access policies
test/lift_models_test.dart            Floor-label and OCR parser tests
```

## Data and current camera connection

The Supabase schema contains `lift_status` for six lifts and `lift_floor_queues` for the existing per-floor queue records. This version of the app reads `lift_status` and sends camera measurements for **Lift 1 only**. Other lift cards show their latest database values; they become marked stale when no source has updated them recently. Connecting actual data sources for Lifts 2–6 is a separate integration task.

The camera is a mobile input for Lift 1. It reads a visible floor number and counts people visible in the cabin view. It does not automatically know a physical lift's floor when no floor indicator is visible, and it does not control lift hardware. The count can miss people who are hidden, too small in the frame or difficult to distinguish. The current detector has not been validated to a measured accuracy for CHRIST lift cabins, especially for rear-facing passengers; evaluate it with representative phone footage before relying on the count operationally.

## Supabase setup

The project URL and **publishable** key are configured in `lib/core/supabase_config.dart`. A publishable key is appropriate in a mobile client only when Row Level Security and minimal grants are enabled. Never put a Supabase secret or `service_role` key in Flutter.

To create the lift tables in a new Supabase project, run `supabase/schema.sql` in the SQL Editor. The script creates or seeds the six `lift_status` rows and the floor queue rows without deleting existing data. It enables RLS, configures Realtime, and limits public-client updates to telemetry columns on the camera-enabled Lift 1 row. Re-running it is safe for existing rows and refreshes the policies in the script.

For actual sensor hardware, send telemetry through a trusted server or Edge Function that authenticates each device. Do not give a public mobile key permission to change a lift's source or update other lifts.

## Run on Android

1. Install Flutter, Android Studio and the Android SDK required by the installed Flutter plugins.
2. Open this project folder in Android Studio or a terminal.
3. Fetch dependencies:

   ```powershell
   flutter pub get
   ```

4. Generate launcher icons if needed:

   ```powershell
   dart run flutter_launcher_icons
   ```

5. Connect an Android phone with USB debugging enabled, approve the device prompt, then run:

   ```powershell
   flutter devices
   flutter run
   ```

6. Allow camera access. The rear camera starts when CampusFlow opens and stops when the app is paused or closed. Use the camera-switch control to select front/rear, **Pause** to stop manually, and **Retry** if permission or camera startup fails. If camera permission was denied earlier, enable it under Android Settings → Apps → CampusFlow → Permissions.

To create a debug APK:

```powershell
flutter build apk --debug
```

## Check the project

```powershell
flutter analyze
flutter test
```

The tests cover floor labels and numeric marker parsing. They do not measure live camera accuracy. For a basic camera check, hold a large, clear number such as `0`, `-1`, or `4` in view and check the Floor tracking screen. To check people counting, place people in the cabin camera view and inspect Cabin count. In Supabase Table Editor, the `lift_1` row should receive updates; its latest values should then appear in the app.

## Models and privacy

Person detection uses a community YOLOv8n TensorFlow Lite float16 export with the COCO label set. The app uses its `person` class and then checks pose landmarks in each detection crop. This visibility filter is an estimate; it is not a guarantee that a measured percentage of the body is visible. Model attribution and license details are available from [SpotLab/YOLOv8Detection](https://huggingface.co/SpotLab/YOLOv8Detection). The runtime is [flutter_vision](https://pub.dev/packages/flutter_vision); OCR uses Google ML Kit Text Recognition and the visibility check uses Google ML Kit Pose Detection.

Video is processed on-device and is not uploaded. Supabase receives aggregate telemetry only.
