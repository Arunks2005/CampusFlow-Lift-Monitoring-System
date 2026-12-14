import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_vision/flutter_vision.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../models/lift_models.dart';
import 'lift_repository.dart';
import 'cabin_visibility.dart';

/// Owns the in-app camera preview and on-device floor/person inference.
/// Video frames are never sent to Supabase; only aggregate telemetry is sent.
class CameraMonitorService extends ChangeNotifier {
  CameraMonitorService(this._repository);
  final LiftRepository _repository;

  CameraController? controller;
  List<CameraDescription> _availableCameras = const [];
  CameraLensDirection _preferredLensDirection = CameraLensDirection.back;
  final _visibility = CabinVisibility();
  YoloModel? _personModel;
  final TextRecognizer _textRecognizer = TextRecognizer();
  bool isStarting = false;
  bool isRunning = false;
  bool isAvailable = false;
  String? errorMessage;
  String? peopleCountWarning;
  String? floorReadingWarning;
  String statusMessage = 'Starting the camera…';
  String detectedText = 'Waiting for a floor marker…';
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
  bool _floorBusy = false;
  bool _peopleProcessingFailed = false;

  LiftDirection get direction => _direction;
  String get cameraLensLabel => activeCameraLabel;

  bool get canSwitchCamera =>
      _availableCameras.any(
        (camera) => camera.lensDirection == CameraLensDirection.front,
      ) &&
      _availableCameras.any(
        (camera) => camera.lensDirection == CameraLensDirection.back,
      );

  String get activeCameraLabel {
    final lens = controller?.description.lensDirection;
    return lens == CameraLensDirection.front ? 'Front camera' : 'Rear camera';
  }

  Future<void> start() async {
    if (isStarting || isRunning || _disposed) return;
    final resetPoseDetector = _peopleProcessingFailed;
    isStarting = true;
    errorMessage = null;
    peopleCountWarning = null;
    floorReadingWarning = null;
    _peopleProcessingFailed = false;
    statusMessage = 'Requesting camera access…';
    notifyListeners();
    try {
      if (resetPoseDetector) await _visibility.reset();
      if (!Platform.isAndroid && !Platform.isIOS) {
        throw UnsupportedError(
          'The live camera and AI count are available in the Android/iOS app.',
        );
      }
      _availableCameras = await availableCameras();
      if (_availableCameras.isEmpty) {
        throw StateError('No camera was found on this device.');
      }
      final preferredIndex = _availableCameras.indexWhere(
        (camera) => camera.lensDirection == _preferredLensDirection,
      );
      final rearIndex = _availableCameras.indexWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
      );
      final index = preferredIndex >= 0
          ? preferredIndex
          : rearIndex >= 0
          ? rearIndex
          : 0;
      await _activateCamera(_availableCameras[index]);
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

  /// Switches between the front and rear cameras while keeping the same
  /// on-device detector and OCR recognizer alive.
  Future<void> switchCamera() async {
    if (isStarting || !isRunning || _disposed || !canSwitchCamera) return;
    final currentLens = controller?.description.lensDirection;
    if (currentLens == null) return;
    final targetLens = currentLens == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    final target = _availableCameras.firstWhere(
      (camera) => camera.lensDirection == targetLens,
    );

    isStarting = true;
    isRunning = false;
    isAvailable = false;
    errorMessage = null;
    statusMessage =
        'Switching to ${targetLens == CameraLensDirection.front ? 'front' : 'rear'} camera…';
    notifyListeners();
    try {
      await _releaseCameraController();
      _preferredLensDirection = targetLens;
      await _activateCamera(target);
    } catch (error) {
      errorMessage = _friendlyError(error);
      statusMessage = 'Camera could not be switched';
      await _releaseCameraController();
      isAvailable = false;
      isRunning = false;
    } finally {
      isStarting = false;
      notifyListeners();
    }
  }

  Future<void> _activateCamera(CameraDescription camera) async {
    _preferredLensDirection = camera.lensDirection;
    final nextController = CameraController(
      camera,
      // Higher input detail helps the detector; inference stays single-frame.
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );
    controller = nextController;
    await nextController.initialize();
    await nextController.lockCaptureOrientation(DeviceOrientation.portraitUp);
    if (_disposed) {
      await nextController.dispose();
      controller = null;
      return;
    }
    isAvailable = true;
    statusMessage = 'Camera ready. Preparing on-device detection…';
    notifyListeners();

    _personModel ??= await YoloModel.load(
      modelPath: 'assets/models/yolov8n_float16.tflite',
      labelsPath: 'assets/models/coco_labels.txt',
      accelerator: Accelerator.cpu,
      numThreads: 4,
    );
    if (_disposed) return;
    await nextController.startImageStream(_processFrame);
    isRunning = true;
    statusMessage =
        'Live • ${activeCameraLabel.toLowerCase()} • counting people and reading floor labels';
    notifyListeners();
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
    if (cameraController == null || !cameraController.value.isInitialized) {
      return;
    }

    // OCR has its own schedule and starts before YOLO/pose inference. A slow
    // cabin-count frame must not delay floor-number capture.
    final now = DateTime.now();
    if (!_floorBusy &&
        now.difference(_lastOcrAt) >= const Duration(milliseconds: 350)) {
      _lastOcrAt = now;
      _floorBusy = true;
      unawaited(_readFloorSafely(image, cameraController));
    }

    if (model == null || _peopleProcessingFailed) return;
    if (_inferenceBusy) return;
    _inferenceBusy = true;
    try {
      final camera = cameraController.description;
      final rotation = Platform.isAndroid
          ? CameraFrame.rotationFor(
              sensorOrientation: camera.sensorOrientation,
              deviceOrientation: CameraFrame.degreesFor(
                cameraController.value.deviceOrientation.name,
              ),
              frontCamera: camera.lensDirection == CameraLensDirection.front,
            )
          : 0;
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
          rotation: rotation,
        ),
      );
      if (result != null && !_disposed) {
        var count = 0;
        for (final person in result.detections) {
          if (_disposed || controller != cameraController) return;
          if (person.label.toLowerCase() == 'person' &&
              person.confidence >= 0.35 &&
              await _visibility.accepts(
                image,
                person.box,
                rotation,
                Platform.isAndroid,
              )) {
            count++;
          }
        }
        if (_disposed || controller != cameraController) return;
        _recordCount(count);
      }
    } catch (error) {
      if (!_disposed) {
        debugPrint('Camera inference issue: $error');
        _peopleProcessingFailed = true;
        peopleCountWarning = 'People counting paused after a camera-processing error. Floor-number scanning continues. Pause, then Retry the camera to try again.';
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
    peopleCountWarning = null;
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
    if (image.planes.isEmpty || _disposed) return;
    final rotationDegrees = Platform.isAndroid
        ? CameraFrame.rotationFor(
            sensorOrientation: cameraController.description.sensorOrientation,
            deviceOrientation: CameraFrame.degreesFor(
              cameraController.value.deviceOrientation.name,
            ),
            frontCamera:
                cameraController.description.lensDirection ==
                CameraLensDirection.front,
          )
        : 0;
    // CameraX may report YUV_420_888 even when NV21 was requested. The
    // camera package documents that its streamed bytes are NV21 in that
    // configuration, which is the byte layout ML Kit expects here.
    final format = Platform.isAndroid
        ? InputImageFormat.nv21
        : InputImageFormat.bgra8888;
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
    if (_disposed || controller != cameraController) return;
    floorReadingWarning = null;
    final text = recognized.text.trim();
    final floor = parseFloorText(text);
    if (floor != null && detectedText != text) {
      detectedText = text;
      notifyListeners();
    }
    if (floor == null) {
      _floorCandidate = null;
      _floorCandidateHits = 0;
      return;
    }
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
        unawaited(_publishIfReady(force: true));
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
    unawaited(_publishIfReady(force: true));
  }

  Future<void> _readFloorSafely(
    CameraImage image,
    CameraController cameraController,
  ) async {
    try {
      await _readFloor(image, cameraController);
    } catch (error) {
      if (!_disposed && controller == cameraController) {
        debugPrint('Floor OCR issue: $error');
        floorReadingWarning = 'Floor-number reading had a temporary issue.';
        notifyListeners();
      }
    } finally {
      _floorBusy = false;
    }
  }

  Future<void> _publishIfReady({bool force = false}) async {
    final floor = detectedFloor;
    if (_disposed || lastDetectionAt == null) return;
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastPublishedAt) < const Duration(seconds: 15)) {
      return;
    }
    _lastPublishedAt = now;
    try {
      await _repository.updateCameraLift(
        floor: floor,
        direction: floor == null ? null : _direction,
        people: peopleCount,
      );
      errorMessage = null;
    } catch (error) {
      debugPrint('Lift status update failed: $error');
      errorMessage = 'Lift status could not sync. Check your connection.';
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
    await _releaseCameraController();
    final model = _personModel;
    _personModel = null;
    if (model != null) await model.dispose();
    isAvailable = false;
  }

  Future<void> _releaseCameraController() async {
    final activeController = controller;
    controller = null;
    if (activeController != null) {
      try {
        if (activeController.value.isStreamingImages) {
          await activeController.stopImageStream();
        }
        while (_inferenceBusy || _floorBusy) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        await activeController.dispose();
      } catch (_) {
        // The camera may already have been released by Android/iOS lifecycle.
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_disposeResources());
    super.dispose();
  }

  Future<void> _disposeResources() async {
    await _stopResources();
    await _textRecognizer.close();
    await _visibility.close();
  }
}
