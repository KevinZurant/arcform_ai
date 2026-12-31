import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../geometry/ball_trajectory_fitter.dart';
import '../geometry/pose_point.dart';
import '../geometry/pose_sequence_smoother.dart';
import '../geometry/shot_phase_detector.dart';
import '../models/shooting_hand.dart';
import '../models/shot_metrics.dart';
import 'ball_trajectory_tracker.dart';
import 'video_frame_extractor.dart';

/// Result returned after scanning all extracted frames with ML Kit.
class SequenceAnalysisResult {
  final List<PoseFrame> frames;
  final ShotMetrics metrics;
  final List<String> keyframeImagePaths;
  final BallArcTrajectory? ballArc;

  const SequenceAnalysisResult({
    required this.frames,
    required this.metrics,
    required this.keyframeImagePaths,
    this.ballArc,
  });
}

/// Runs on-device ML Kit Accurate Pose Detection on extracted still frames
/// and feeds the resulting sequence into [ShotPhaseDetector].
class PoseSequenceAnalyzer {
  final VideoFrameExtractor _frameExtractor;
  final BallTrajectoryTracker _ballTracker;

  PoseSequenceAnalyzer({
    VideoFrameExtractor? frameExtractor,
    BallTrajectoryTracker? ballTracker,
  })  : _frameExtractor =
            frameExtractor ?? const MethodChannelVideoFrameExtractor(),
        _ballTracker = ballTracker ?? const BallTrajectoryTracker();

  Future<SequenceAnalysisResult> analyzeVideo({
    required String videoPath,
    required ShootingHand hand,
    void Function(double progress, String stage)? onProgress,
  }) async {
    onProgress?.call(0.05, 'extracting');
    final extracted = await _frameExtractor.extractFrames(
      videoPath,
      targetFps: 15,
      maxDurationSec: 10,
    );

    final detector = PoseDetector(
      options: PoseDetectorOptions(
        mode: PoseDetectionMode.single,
        model: PoseDetectionModel.accurate,
      ),
    );

    final poseFrames = <PoseFrame>[];
    try {
      for (var i = 0; i < extracted.length; i++) {
        final item = extracted[i];
        final inputImage = InputImage.fromFilePath(item.path);
        final poses = await detector.processImage(inputImage);

        if (poses.isNotEmpty) {
          poseFrames.add(
            _convertPose(
              poses.first,
              timestampMs: item.timestampMs,
              width: item.width.toDouble(),
              height: item.height.toDouble(),
            ),
          );
        } else {
          poseFrames.add(
            PoseFrame(
              timestampMs: item.timestampMs,
              imageWidth: item.width.toDouble(),
              imageHeight: item.height.toDouble(),
              landmarks: const {},
            ),
          );
        }

        final ratio = (i + 1) / extracted.length;
        onProgress?.call(0.15 + ratio * 0.65, 'detecting');
      }
    } finally {
      await detector.close();
    }

    onProgress?.call(0.85, 'analyzing');
    final smoothedFrames = PoseSequenceSmoother.fillShortGaps(poseFrames);
    final metrics = ShotPhaseDetector.analyzeSequence(smoothedFrames, hand);
    if (metrics == null) {
      throw const ShotNotDetectedException(
        'Could not detect a complete shooting motion. Try a clear side-angle clip.',
      );
    }

    final ballArc = await _ballTracker.trackFromExtractedFrames(
      extractedFrames: extracted,
      poseFrames: smoothedFrames,
      metrics: metrics,
      hand: hand,
    );

    final keyframes = <String>[
      if (metrics.setPointIndex < extracted.length)
        extracted[metrics.setPointIndex].path,
      if (metrics.releaseIndex < extracted.length)
        extracted[metrics.releaseIndex].path,
      if (metrics.followThroughIndex < extracted.length)
        extracted[metrics.followThroughIndex].path,
    ];

    return SequenceAnalysisResult(
      frames: smoothedFrames,
      metrics: metrics,
      keyframeImagePaths: keyframes,
      ballArc: ballArc,
    );
  }

  PoseFrame _convertPose(
    Pose pose, {
    required int timestampMs,
    required double width,
    required double height,
  }) {
    final mapping = <PoseLandmarkType, PoseLandmarkId>{
      PoseLandmarkType.nose: PoseLandmarkId.nose,
      PoseLandmarkType.leftShoulder: PoseLandmarkId.leftShoulder,
      PoseLandmarkType.rightShoulder: PoseLandmarkId.rightShoulder,
      PoseLandmarkType.leftElbow: PoseLandmarkId.leftElbow,
      PoseLandmarkType.rightElbow: PoseLandmarkId.rightElbow,
      PoseLandmarkType.leftWrist: PoseLandmarkId.leftWrist,
      PoseLandmarkType.rightWrist: PoseLandmarkId.rightWrist,
      PoseLandmarkType.leftHip: PoseLandmarkId.leftHip,
      PoseLandmarkType.rightHip: PoseLandmarkId.rightHip,
      PoseLandmarkType.leftKnee: PoseLandmarkId.leftKnee,
      PoseLandmarkType.rightKnee: PoseLandmarkId.rightKnee,
      PoseLandmarkType.leftAnkle: PoseLandmarkId.leftAnkle,
      PoseLandmarkType.rightAnkle: PoseLandmarkId.rightAnkle,
    };

    final landmarks = <PoseLandmarkId, PosePoint>{};
    for (final entry in mapping.entries) {
      final lm = pose.landmarks[entry.key];
      if (lm != null) {
        landmarks[entry.value] = PosePoint(
          x: lm.x,
          y: lm.y,
          z: lm.z,
          likelihood: lm.likelihood,
        );
      }
    }

    return PoseFrame(
      timestampMs: timestampMs,
      imageWidth: width,
      imageHeight: height,
      landmarks: landmarks,
    );
  }
}

class ShotNotDetectedException implements Exception {
  final String message;

  const ShotNotDetectedException(this.message);

  @override
  String toString() => message;
}
