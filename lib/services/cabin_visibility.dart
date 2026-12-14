import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

/// Each candidate is assessed independently so a neighbouring passenger
/// cannot contribute landmarks outside this person's detection box.
class CabinVisibility {
  PoseDetector _detector = _createDetector();

  static PoseDetector _createDetector() => PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.single),
  );

  // Paired landmarks avoid giving extra weight to fingers or facial landmarks.
  static const joints = [
    PoseLandmarkType.leftShoulder,
    PoseLandmarkType.rightShoulder,
    PoseLandmarkType.leftElbow,
    PoseLandmarkType.rightElbow,
    PoseLandmarkType.leftWrist,
    PoseLandmarkType.rightWrist,
    PoseLandmarkType.leftHip,
    PoseLandmarkType.rightHip,
    PoseLandmarkType.leftKnee,
    PoseLandmarkType.rightKnee,
    PoseLandmarkType.leftAnkle,
    PoseLandmarkType.rightAnkle,
  ];

  Future<bool> accepts(
    CameraImage frame,
    Rect box,
    int rotation,
    bool android,
  ) async {
    final sideways = rotation == 90 || rotation == 270;
    final upright = Size(
      (sideways ? frame.height : frame.width).toDouble(),
      (sideways ? frame.width : frame.height).toDouble(),
    );
    final area = box.intersect(Offset.zero & upright);
    if (area.width < 8 || area.height < 8) return false;

    // Pose Detection needs a sufficiently large input. The old code shrank
    // every person crop to at most 320 px, which could fail inside ML Kit.
    // Fit the crop into a 480 px square and letterbox it without stretching.
    const inputSize = 480;
    final scale = math.min(inputSize / area.width, inputSize / area.height);
    final contentWidth = ((area.width * scale).floor() & ~1).clamp(
      2,
      inputSize,
    );
    final contentHeight = ((area.height * scale).floor() & ~1).clamp(
      2,
      inputSize,
    );
    final padLeft = ((inputSize - contentWidth) ~/ 2) & ~1;
    final padTop = ((inputSize - contentHeight) ~/ 2) & ~1;

    final plane = frame.planes.first;
    final src = plane.bytes;
    final stride = plane.bytesPerRow;
    final buffer = Uint8List(
      android ? inputSize * inputSize * 3 ~/ 2 : inputSize * inputSize * 4,
    );
    if (android &&
        (frame.planes.length != 1 ||
            stride < frame.width ||
            src.length < stride * frame.height * 3 ~/ 2)) {
      throw StateError('Camera did not supply a valid packed NV21 frame.');
    }
    if (android) {
      buffer.fillRange(0, inputSize * inputSize, 16);
      buffer.fillRange(inputSize * inputSize, buffer.length, 128);
    } else {
      // The camera stream is BGRA on iOS. Use an opaque black letterbox.
      for (var alpha = 3; alpha < buffer.length; alpha += 4) {
        buffer[alpha] = 255;
      }
    }

    for (var y = 0; y < contentHeight; y++) {
      for (var x = 0; x < contentWidth; x++) {
        final u = (area.left + (x + 0.5) * area.width / contentWidth).floor();
        final v = (area.top + (y + 0.5) * area.height / contentHeight).floor();
        final (sx, sy) = switch (rotation) {
          90 => (v, frame.height - 1 - u),
          180 => (frame.width - 1 - u, frame.height - 1 - v),
          270 => (frame.width - 1 - v, u),
          _ => (u, v),
        };
        if (sx < 0 || sy < 0 || sx >= frame.width || sy >= frame.height) {
          continue;
        }
        final destX = padLeft + x;
        final destY = padTop + y;
        final pixel = destY * inputSize + destX;
        if (android) {
          buffer[pixel] = src[sy * stride + sx];
          if (destX.isEven && destY.isEven) {
            final uv = stride * frame.height + (sy ~/ 2) * stride + (sx & ~1);
            final out =
                inputSize * inputSize + (destY ~/ 2) * inputSize + destX;
            if (uv + 1 < src.length && out + 1 < buffer.length) {
              buffer[out] = src[uv];
              buffer[out + 1] = src[uv + 1];
            }
          }
        } else {
          final sourceOffset = sy * stride + sx * 4;
          if (sourceOffset + 4 <= src.length) {
            buffer.setRange(pixel * 4, pixel * 4 + 4, src, sourceOffset);
          }
        }
      }
    }

    final poses = await _detector.processImage(
      InputImage.fromBytes(
        bytes: buffer,
        metadata: InputImageMetadata(
          size: Size(inputSize.toDouble(), inputSize.toDouble()),
          rotation: InputImageRotation.rotation0deg,
          format: android ? InputImageFormat.nv21 : InputImageFormat.bgra8888,
          bytesPerRow: android ? inputSize : inputSize * 4,
        ),
      ),
    );
    return poses.any(
      (pose) =>
          joints.where((joint) {
            final p = pose.landmarks[joint];
            return p != null &&
                p.likelihood >= 0.7 &&
                p.x >= 0 &&
                p.y >= 0 &&
                p.x < inputSize &&
                p.y < inputSize;
          }).length >
          joints.length ~/ 2,
    );
  }

  Future<void> reset() async {
    await _detector.close();
    _detector = _createDetector();
  }

  Future<void> close() => _detector.close();
}
