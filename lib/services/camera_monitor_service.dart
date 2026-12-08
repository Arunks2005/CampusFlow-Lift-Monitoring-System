import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_vision/flutter_vision.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../models/lift_models.dart';
import 'lift_repository.dart';

/// Owns the in-app camera preview and on-device floor/person inference.
/// Video frames are never sent to Supabase; only aggregate telemetry is sent.
class CameraMonitorService extends ChangeNotifier {
  CameraMonitorService(this._repository);
  final LiftRepository _repository;

  CameraController? controller;
  YoloModel? _personModel;
  final TextRecognizer _textRecognizer = TextRecognizer();
  bool isStarting = false;
  bool isRunning = false;
  bool isAvailable = false;
  String? errorMessage;
  String statusMessage = 'Starting the camera…';
  int? detectedFloor;
  int peopleCount = 0;
  DateTime? lastDetectionAt;

  DateTime _lastOcrAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastPublishedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;
  int? _floorCandidate;
  int _floorCandidateHits = 0;
  final List<int> _recentCounts = [];
  LiftDirection _direction = LiftDirection.idle;
  int? _previousConfirmedFloor;
  DateTime? _previousFloorTime;
  bool _inferenceBusy = false;

  Future<void> start() async {
    if (isStarting || isRunning || _disposed) return;
    isStarting = true;
    errorMessage = null;
    statusMessage = 'Requesting camera access…';
    notifyListeners();
    try {
      if (!Platform.isAndroid && !Platform.isIOS) {
        throw UnsupportedError(
          'The live camera and AI count are available in the Android/iOS app.',
        );
      }
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw StateError('No camera was found on this device.');
      }
      final camera = cameras.firstWhere(
        (entry) => entry.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final nextController = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      controller = nextController;
      await nextController.initialize();
      await nextController.lockCaptureOrientation(DeviceOrientation.portraitUp);
      isAvailable = true;
      statusMessage = 'Camera ready. Loading the people detector…';
      notifyListeners();

      _personModel = await YoloModel.load(
        modelPath: 'assets/models/yolov8n_float16.tflite',
        labelsPath: 'assets/models/coco_labels.txt',
        accelerator: Accelerator.cpu,
        numThreads: 4,
      );
      await nextController.startImageStream(_processFrame);
      isRunning = true;
      statusMessage =
          'Live camera • detecting people and reading floor markers';
      notifyListeners();
    } catch (error) {
      errorMessage = _friendlyError(error);
      statusMessage = 'Camera is not active';
      await _stopResources();
      notifyListeners();
    } finally {
      isStarting = false;
      notifyListeners();
    }
  }

  String _friendlyError(Object error) {
    final message = error.toString();
    if (message.toLowerCase().contains('permission')) {
      return 'Camera permission is denied. Allow camera access for CampusFlow in your phone settings, then tap Retry.';
    }
    if (message.toLowerCase().contains('asset') ||
        message.toLowerCase().contains('not_found')) {
      return 'The on-device people model could not load. Confirm the model and labels are included as Flutter assets.';
    }
    return message.replaceFirst('Exception: ', '');
  }

  Future<void> _processFrame(CameraImage image) async {
    final cameraController = controller;
    final model = _personModel;
    if (cameraController == null ||
        model == null ||
        !cameraController.value.isInitialized) {
      return;
    }
    if (_inferenceBusy) return;
    _inferenceBusy = true;
    try {
      final camera = cameraController.description;
      final result = await model.detectFrame(
        CameraFrame(
          width: image.width,
          height: image.height,
          format: Platform.isAndroid ? FrameFormat.nv21 : FrameFormat.bgra8888,
          planes: [
            for (final plane in image.planes)
              FramePlane(
                bytes: plane.bytes,
                bytesPerRow: plane.bytesPerRow,
                bytesPerPixel: plane.bytesPerPixel ?? 1,
              ),
          ],
          rotation: Platform.isAndroid
              ? CameraFrame.rotationFor(
                  sensorOrientation: camera.sensorOrientation,
                  deviceOrientation: CameraFrame.degreesFor(
                    cameraController.value.deviceOrientation.name,
                  ),
                  frontCamera:
                      camera.lensDirection == CameraLensDirection.front,
                )
              : 0,
        ),
      );
      if (result != null && !_disposed) {
        final count = result.detections
            .where(
              (detection) =>
                  detection.label.toLowerCase() == 'person' &&
                  detection.confidence >= 0.35,
            )
            .length;
        _recordCount(count);
      }

      final now = DateTime.now();
      if (now.difference(_lastOcrAt) >= const Duration(milliseconds: 1300)) {
        _lastOcrAt = now;
        await _readFloor(image, cameraController);
      }
    } catch (error) {
      if (!_disposed) {
        errorMessage = 'Camera processing issue: ${error.toString()}';
        notifyListeners();
      }
    } finally {
      _inferenceBusy = false;
    }
  }

  void _recordCount(int rawCount) {
    _recentCounts.add(rawCount);
    if (_recentCounts.length > 5) _recentCounts.removeAt(0);
    final sorted = [..._recentCounts]..sort();
    final smoothed = sorted[sorted.length ~/ 2];
    final changed = peopleCount != smoothed;
    peopleCount = smoothed;
    lastDetectionAt = DateTime.now();
    if (changed) {
      notifyListeners();
    }
    // Count changes publish immediately. This heartbeat keeps an unchanged
    // camera reading fresh in the live dashboard without writing every frame.
    unawaited(_publishIfReady(force: changed));
  }

  Future<void> _readFloor(
    CameraImage image,
    CameraController cameraController,
  ) async {
    if (image.planes.isEmpty) return;
    final rotationDegrees = Platform.isAndroid
        ? CameraFrame.rotationFor(
            sensorOrientation: cameraController.description.sensorOrientation,
            deviceOrientation: CameraFrame.degreesFor(
              cameraController.value.deviceOrientation.name,
            ),
            frontCamera: false,
          )
        : 0;
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return;
    final rotation = InputImageRotationValue.fromRawValue(rotationDegrees);
    if (rotation == null) return;
    final input = InputImage.fromBytes(
      bytes: image.planes.first.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
    final recognized = await _textRecognizer.processImage(input);
    final floor = parseFloorText(recognized.text);
    if (floor == null) return;
    if (_floorCandidate == floor) {
      _floorCandidateHits++;
    } else {
      _floorCandidate = floor;
      _floorCandidateHits = 1;
    }
    final now = DateTime.now();
    if (_floorCandidateHits < 2) return;
    if (detectedFloor == floor) {
      if (_direction != LiftDirection.idle &&
          _previousFloorTime != null &&
          now.difference(_previousFloorTime!) >= const Duration(seconds: 5)) {
        _direction = LiftDirection.idle;
        statusMessage = 'Reading ${floorLabel(floor)} • idle';
        notifyListeners();
        await _publishIfReady(force: true);
      }
      return;
    }

    final previous = _previousConfirmedFloor;
    if (previous != null && floor != previous) {
      _direction = floor > previous ? LiftDirection.up : LiftDirection.down;
    } else if (_previousFloorTime != null &&
        now.difference(_previousFloorTime!) > const Duration(seconds: 5)) {
      _direction = LiftDirection.idle;
    }
    detectedFloor = floor;
    _previousConfirmedFloor = floor;
    _previousFloorTime = now;
    statusMessage =
        'Reading ${floorLabel(floor)} • ${_direction.label.toLowerCase()}';
    notifyListeners();
    await _publishIfReady(force: true);
  }

  Future<void> _publishIfReady({bool force = false}) async {
    final floor = detectedFloor;
    if (floor == null || _disposed) return;
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastPublishedAt) < const Duration(seconds: 15)) {
      return;
    }
    _lastPublishedAt = now;
    try {
      await _repository.updateCameraLift(
        floor: floor,
        direction: _direction,
        people: peopleCount,
      );
      errorMessage = null;
    } catch (error) {
      errorMessage = 'Supabase update failed: ${error.toString()}';
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> stop() async {
    isRunning = false;
    statusMessage = 'Camera paused';
    await _stopResources();
    if (!_disposed) notifyListeners();
  }

  Future<void> _stopResources() async {
    final activeController = controller;
    controller = null;
    if (activeController != null) {
      try {
        if (activeController.value.isStreamingImages) {
          await activeController.stopImageStream();
        }
        await activeController.dispose();
      } catch (_) {
        // The camera may already have been released by Android/iOS lifecycle.
      }
    }
    final model = _personModel;
    _personModel = null;
    if (model != null) await model.dispose();
    isAvailable = false;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_stopResources());
    unawaited(_textRecognizer.close());
    super.dispose();
  }
}
