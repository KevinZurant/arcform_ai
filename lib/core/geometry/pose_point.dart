/// Pure-Dart representation of pose landmarks used across geometry math,
/// phase detection, persistence, and HUD rendering.
enum PoseLandmarkId {
  nose,
  leftShoulder,
  rightShoulder,
  leftElbow,
  rightElbow,
  leftWrist,
  rightWrist,
  leftHip,
  rightHip,
  leftKnee,
  rightKnee,
  leftAnkle,
  rightAnkle,
}

/// A single 3D keypoint with visibility likelihood in `[0, 1]`.
class PosePoint {
  final double x;
  final double y;
  final double z;
  final double likelihood;

  const PosePoint({
    required this.x,
    required this.y,
    this.z = 0.0,
    this.likelihood = 1.0,
  });

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        'z': z,
        'l': likelihood,
      };

  factory PosePoint.fromJson(Map<String, dynamic> json) {
    return PosePoint(
      x: (json['x'] as num).toDouble(),
      y: (json['y'] as num).toDouble(),
      z: (json['z'] as num?)?.toDouble() ?? 0.0,
      likelihood: (json['l'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

/// One analyzed video frame with timestamp, pixel dimensions, and landmarks.
class PoseFrame {
  final int timestampMs;
  final double imageWidth;
  final double imageHeight;
  final Map<PoseLandmarkId, PosePoint> landmarks;

  const PoseFrame({
    required this.timestampMs,
    required this.imageWidth,
    required this.imageHeight,
    required this.landmarks,
  });

  PosePoint? operator [](PoseLandmarkId id) => landmarks[id];

  Map<String, dynamic> toJson() => {
        'ts': timestampMs,
        'w': imageWidth,
        'h': imageHeight,
        'lm': {
          for (final entry in landmarks.entries) entry.key.name: entry.value.toJson(),
        },
      };

  factory PoseFrame.fromJson(Map<String, dynamic> json) {
    final rawMap = json['lm'] as Map<String, dynamic>? ?? const {};
    final parsed = <PoseLandmarkId, PosePoint>{};
    for (final entry in rawMap.entries) {
      final id = PoseLandmarkId.values.where((e) => e.name == entry.key).firstOrNull;
      if (id != null && entry.value is Map<String, dynamic>) {
        parsed[id] = PosePoint.fromJson(entry.value as Map<String, dynamic>);
      }
    }
    return PoseFrame(
      timestampMs: (json['ts'] as num).toInt(),
      imageWidth: (json['w'] as num).toDouble(),
      imageHeight: (json['h'] as num).toDouble(),
      landmarks: parsed,
    );
  }
}
