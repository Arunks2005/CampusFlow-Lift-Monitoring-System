import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

/// Each candidate is assessed independently so a neighbouring passenger
/// cannot contribute landmarks outside this person's detection box.
class CabinVisibility {
  final _detector = PoseDetector(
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
    final scale = math.min(1.0, 320 / math.max(area.width, area.height));
    final w = (area.width * scale).floor() & ~1;
    final h = (area.height * scale).floor() & ~1;
    if (w < 2 || h < 2) return false;
    final plane = frame.planes.first;
    final src = plane.bytes;
    final stride = plane.bytesPerRow;
    final buffer = Uint8List(android ? w * h * 3 ~/ 2 : w * h * 4);
    if (android &&
        (frame.planes.length != 1 ||
            src.length < stride * frame.height * 3 ~/ 2)) {
      throw StateError('Camera did not supply a packed NV21 frame.');
    }
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final u = (area.left + (x + 0.5) * area.width / w).floor();
        final v = (area.top + (y + 0.5) * area.height / h).floor();
        final (sx, sy) = switch (rotation) {
          90 => (v, frame.height - 1 - u),
          180 => (frame.width - 1 - u, frame.height - 1 - v),
          270 => (frame.width - 1 - v, u),
          _ => (u, v),
        };
        final pixel = y * w + x;
        if (android) {
          buffer[pixel] = src[sy * stride + sx];
          if (x.isEven && y.isEven) {
            final uv = stride * frame.height + (sy ~/ 2) * stride + (sx & ~1);
            final out = w * h + (y ~/ 2) * w + x;
            buffer[out] = src[uv];
            buffer[out + 1] = src[uv + 1];
          }
        } else {
          buffer.setRange(pixel * 4, pixel * 4 + 4, src, sy * stride + sx * 4);
        }
      }
    }
    final poses = await _detector.processImage(
      InputImage.fromBytes(
        bytes: buffer,
        metadata: InputImageMetadata(
          size: Size(w.toDouble(), h.toDouble()),
          rotation: InputImageRotation.rotation0deg,
          format: android ? InputImageFormat.nv21 : InputImageFormat.bgra8888,
          bytesPerRow: android ? w : w * 4,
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
                p.x < w &&
                p.y < h;
          }).length >
          joints.length ~/ 2,
    );
  }

  Future<void> close() => _detector.close();
}
