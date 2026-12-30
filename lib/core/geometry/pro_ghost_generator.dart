import 'dart:math';

import '../models/shooting_hand.dart';
import '../models/shot_metrics.dart';
import 'geometry_math.dart';
import 'pose_point.dart';

/// Sequence-wide median anatomical limb lengths locked for one shooter clip so
/// the Pro Form Ghost never balloons or jitters when individual joints flicker.
class ShooterProportions {
  final double torsoLen;
  final double upperArmLen;
  final double forearmLen;
  final double thighLen;
  final double shinLen;

  const ShooterProportions({
    required this.torsoLen,
    required this.upperArmLen,
    required this.forearmLen,
    required this.thighLen,
    required this.shinLen,
  });
}

/// Generated textbook high-release reference skeleton aligned to a single user
/// [PoseFrame], plus the target elbow angle and signed deviation (`user - pro`).
class ProGhostOverlayData {
  final PoseFrame ghostFrame;
  final double targetElbowAngle;
  final double? elbowDeltaDeg;
  final int facingSign;

  const ProGhostOverlayData({
    required this.ghostFrame,
    required this.targetElbowAngle,
    required this.elbowDeltaDeg,
    required this.facingSign,
  });
}

/// Pure-Dart generator that constructs an anatomically scaled "Modern High-Release"
/// reference skeleton overlaid directly onto the shooter's torso and limb lengths.
class ProGhostGenerator {
  ProGhostGenerator._();

  // Anatomical ratios relative to torso length.
  static const double _upperArmRatio = 130.0 / 240.0;
  static const double _forearmRatio = 120.0 / 240.0;
  static const double _thighRatio = 190.0 / 240.0;
  static const double _shinRatio = 185.0 / 240.0;

  /// Detects horizontal shooting direction (`+1` facing right, `-1` facing left)
  /// from the release frame using wrist-vs-shoulder X (fallback: nose-vs-shoulder X).
  static int detectFacingSign(
    List<PoseFrame> frames,
    int releaseIndex,
    ShootingHand hand,
  ) {
    if (frames.isEmpty) return 1;
    final idx = releaseIndex.clamp(0, frames.length - 1);
    final frame = frames[idx];
    final isRight = hand == ShootingHand.right;
    final shoulder = frame[
        isRight ? PoseLandmarkId.rightShoulder : PoseLandmarkId.leftShoulder];
    final wrist =
        frame[isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist];
    final nose = frame[PoseLandmarkId.nose];

    if (GeometryMath.isVisible(shoulder) && GeometryMath.isVisible(wrist)) {
      final dx = wrist!.x - shoulder!.x;
      if (dx.abs() > 4.0) return dx >= 0 ? 1 : -1;
    }

    if (GeometryMath.isVisible(shoulder) && GeometryMath.isVisible(nose)) {
      final dx = nose!.x - shoulder!.x;
      if (dx.abs() > 4.0) return dx >= 0 ? 1 : -1;
    }

    return isRight ? 1 : -1;
  }

  /// Computes robust median limb lengths across all valid frames in [frames].
  static ShooterProportions measureSequence(
    List<PoseFrame> frames,
    ShootingHand hand,
  ) {
    final isRight = hand == ShootingHand.right;
    final shoulderId =
        isRight ? PoseLandmarkId.rightShoulder : PoseLandmarkId.leftShoulder;
    final elbowId =
        isRight ? PoseLandmarkId.rightElbow : PoseLandmarkId.leftElbow;
    final wristId =
        isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist;
    final hipId = isRight ? PoseLandmarkId.rightHip : PoseLandmarkId.leftHip;
    final kneeId = isRight ? PoseLandmarkId.rightKnee : PoseLandmarkId.leftKnee;
    final ankleId =
        isRight ? PoseLandmarkId.rightAnkle : PoseLandmarkId.leftAnkle;

    final oppShoulderId =
        isRight ? PoseLandmarkId.leftShoulder : PoseLandmarkId.rightShoulder;
    final oppHipId = isRight ? PoseLandmarkId.leftHip : PoseLandmarkId.rightHip;

    final torsos = <double>[];
    final upperArms = <double>[];
    final forearms = <double>[];
    final thighs = <double>[];
    final shins = <double>[];
    double refHeight = 1280.0;

    for (final frame in frames) {
      if (frame.imageHeight > 0) refHeight = frame.imageHeight;

      final t = _distanceIfVisible(frame[shoulderId], frame[hipId]) ??
          _distanceIfVisible(frame[oppShoulderId], frame[oppHipId]);
      if (t != null) torsos.add(t);

      final ua = _distanceIfVisible(frame[shoulderId], frame[elbowId]);
      if (ua != null) upperArms.add(ua);

      final fa = _distanceIfVisible(frame[elbowId], frame[wristId]);
      if (fa != null) forearms.add(fa);

      final th = _distanceIfVisible(frame[hipId], frame[kneeId]);
      if (th != null) thighs.add(th);

      final sh = _distanceIfVisible(frame[kneeId], frame[ankleId]);
      if (sh != null) shins.add(sh);
    }

    final torsoLen = _median(torsos) ?? (refHeight * 0.16);
    final upperArmLen = _median(upperArms) ?? (torsoLen * _upperArmRatio);
    final forearmLen = _median(forearms) ?? (torsoLen * _forearmRatio);
    final thighLen = _median(thighs) ?? (torsoLen * _thighRatio);
    final shinLen = _median(shins) ?? (torsoLen * _shinRatio);

    return ShooterProportions(
      torsoLen: torsoLen,
      upperArmLen: upperArmLen,
      forearmLen: forearmLen,
      thighLen: thighLen,
      shinLen: shinLen,
    );
  }

  /// Generates a textbook Modern High-Release ghost skeleton aligned to [userFrame].
  ///
  /// Returns `null` when neither the shooter's hip nor shoulder is visible in
  /// [userFrame] so the app never hallucinates a floating giant skeleton.
  static ProGhostOverlayData? buildForFrame({
    required PoseFrame userFrame,
    required int frameIndex,
    required ShotMetrics metrics,
    required ShootingHand hand,
    required int facingSign,
    ShooterProportions? proportions,
  }) {
    final sign = facingSign >= 0 ? 1.0 : -1.0;
    final isRight = hand == ShootingHand.right;

    final shoulderId =
        isRight ? PoseLandmarkId.rightShoulder : PoseLandmarkId.leftShoulder;
    final elbowId =
        isRight ? PoseLandmarkId.rightElbow : PoseLandmarkId.leftElbow;
    final wristId =
        isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist;
    final hipId = isRight ? PoseLandmarkId.rightHip : PoseLandmarkId.leftHip;
    final kneeId = isRight ? PoseLandmarkId.rightKnee : PoseLandmarkId.leftKnee;
    final ankleId =
        isRight ? PoseLandmarkId.rightAnkle : PoseLandmarkId.leftAnkle;

    final uShoulder = userFrame[shoulderId];
    final uElbow = userFrame[elbowId];
    final uWrist = userFrame[wristId];
    final uHip = userFrame[hipId];

    final hasHip = GeometryMath.isVisible(uHip);
    final hasShoulder = GeometryMath.isVisible(uShoulder);
    if (!hasHip && !hasShoulder) {
      return null;
    }

    final props = proportions ?? measureSequence([userFrame], hand);

    // Interpolate textbook Modern High-Release target angles across shot phases.
    final targets = _interpolateTargets(frameIndex, metrics);
    final leanRad = _degToRad(targets.torsoLeanDeg);

    // Anchor at hip when visible; otherwise anchor at shoulder so upper-body clips stay aligned.
    final PosePoint ghostHip;
    final PosePoint ghostShoulder;
    if (hasHip) {
      ghostHip = PosePoint(x: uHip!.x, y: uHip.y);
      ghostShoulder = PosePoint(
        x: ghostHip.x + sign * sin(leanRad) * props.torsoLen,
        y: ghostHip.y - cos(leanRad) * props.torsoLen,
      );
    } else {
      ghostShoulder = PosePoint(x: uShoulder!.x, y: uShoulder.y);
      ghostHip = PosePoint(
        x: ghostShoulder.x - sign * sin(leanRad) * props.torsoLen,
        y: ghostShoulder.y + cos(leanRad) * props.torsoLen,
      );
    }

    // Upper arm vector (for facingRight: 0° = +X, -90° = straight up -Y).
    final upperArmRad = _degToRad(targets.upperArmDeg);
    final ghostElbow = PosePoint(
      x: ghostShoulder.x + sign * cos(upperArmRad) * props.upperArmLen,
      y: ghostShoulder.y + sin(upperArmRad) * props.upperArmLen,
    );

    // Forearm vector rotated from elbow->shoulder by target interior elbow angle so wrist rises overhead.
    final elbowToShoulderRad = atan2(
      ghostShoulder.y - ghostElbow.y,
      ghostShoulder.x - ghostElbow.x,
    );
    final elbowInteriorRad = _degToRad(targets.elbowDeg);
    final forearmRad = elbowToShoulderRad + sign * elbowInteriorRad;
    final ghostWrist = PosePoint(
      x: ghostElbow.x + cos(forearmRad) * props.forearmLen,
      y: ghostElbow.y + sin(forearmRad) * props.forearmLen,
    );

    // Knee forward relative to hip-to-ankle line according to textbook knee load.
    final thighTiltDeg =
        _lerp(5.0, 26.0, ((175.0 - targets.kneeDeg) / 50.0).clamp(0.0, 1.0));
    final thighTiltRad = _degToRad(thighTiltDeg);
    final ghostKnee = PosePoint(
      x: ghostHip.x + sign * sin(thighTiltRad) * props.thighLen,
      y: ghostHip.y + cos(thighTiltRad) * props.thighLen,
    );

    final kneeToHipRad = atan2(
      ghostHip.y - ghostKnee.y,
      ghostHip.x - ghostKnee.x,
    );
    final kneeInteriorRad = _degToRad(targets.kneeDeg);
    final shinRad = kneeToHipRad - sign * kneeInteriorRad;
    final ghostAnkle = PosePoint(
      x: ghostKnee.x + cos(shinRad) * props.shinLen,
      y: ghostKnee.y + sin(shinRad) * props.shinLen,
    );

    final ghostNose = PosePoint(
      x: ghostShoulder.x +
          sign * (sin(leanRad) * props.torsoLen * 0.25 + props.torsoLen * 0.06),
      y: ghostShoulder.y - cos(leanRad) * props.torsoLen * 0.28,
    );

    final landmarks = <PoseLandmarkId, PosePoint>{
      PoseLandmarkId.nose: ghostNose,
      shoulderId: ghostShoulder,
      elbowId: ghostElbow,
      wristId: ghostWrist,
      hipId: ghostHip,
      kneeId: ghostKnee,
      ankleId: ghostAnkle,
    };

    double? elbowDeltaDeg;
    if (hasShoulder &&
        GeometryMath.isVisible(uElbow) &&
        GeometryMath.isVisible(uWrist)) {
      final userElbow =
          GeometryMath.calculateAngle2D(uShoulder!, uElbow!, uWrist!);
      elbowDeltaDeg = userElbow - targets.elbowDeg;
    }

    return ProGhostOverlayData(
      ghostFrame: PoseFrame(
        timestampMs: userFrame.timestampMs,
        imageWidth: userFrame.imageWidth,
        imageHeight: userFrame.imageHeight,
        landmarks: landmarks,
      ),
      targetElbowAngle: targets.elbowDeg,
      elbowDeltaDeg: elbowDeltaDeg,
      facingSign: sign.toInt(),
    );
  }

  static _PhaseTargets _interpolateTargets(int frameIndex, ShotMetrics metrics) {
    final setIdx = metrics.setPointIndex;
    final relIdx = max(setIdx + 1, metrics.releaseIndex);
    final ftIdx = max(relIdx + 1, metrics.followThroughIndex);
    final gatherIdx = max(0, setIdx - max(4, (relIdx - setIdx)));

    const gather = _PhaseTargets(
      elbowDeg: 112.0,
      upperArmDeg: 38.0,
      kneeDeg: 126.0,
      torsoLeanDeg: 10.0,
    );
    const setPoint = _PhaseTargets(
      elbowDeg: 94.0,
      upperArmDeg: -14.0,
      kneeDeg: 128.0,
      torsoLeanDeg: 6.0,
    );
    const release = _PhaseTargets(
      elbowDeg: 168.0,
      upperArmDeg: -62.0,
      kneeDeg: 173.0,
      torsoLeanDeg: 4.0,
    );
    const followThrough = _PhaseTargets(
      elbowDeg: 164.0,
      upperArmDeg: -58.0,
      kneeDeg: 170.0,
      torsoLeanDeg: 5.0,
    );

    if (frameIndex <= gatherIdx) return gather;
    if (frameIndex <= setIdx) {
      final span = max(1, setIdx - gatherIdx);
      return _lerpTargets(
        gather,
        setPoint,
        _easeInOut((frameIndex - gatherIdx) / span),
      );
    }
    if (frameIndex <= relIdx) {
      final span = max(1, relIdx - setIdx);
      return _lerpTargets(
        setPoint,
        release,
        _easeOut((frameIndex - setIdx) / span),
      );
    }
    if (frameIndex <= ftIdx) {
      final span = max(1, ftIdx - relIdx);
      return _lerpTargets(release, followThrough, (frameIndex - relIdx) / span);
    }
    return followThrough;
  }

  static _PhaseTargets _lerpTargets(_PhaseTargets a, _PhaseTargets b, double t) {
    final ct = t.clamp(0.0, 1.0);
    return _PhaseTargets(
      elbowDeg: _lerp(a.elbowDeg, b.elbowDeg, ct),
      upperArmDeg: _lerp(a.upperArmDeg, b.upperArmDeg, ct),
      kneeDeg: _lerp(a.kneeDeg, b.kneeDeg, ct),
      torsoLeanDeg: _lerp(a.torsoLeanDeg, b.torsoLeanDeg, ct),
    );
  }

  static double? _distanceIfVisible(PosePoint? a, PosePoint? b) {
    if (!GeometryMath.isVisible(a) || !GeometryMath.isVisible(b)) return null;
    final dx = a!.x - b!.x;
    final dy = a.y - b.y;
    final len = sqrt(dx * dx + dy * dy);
    return len < 6.0 ? null : len;
  }

  static double? _median(List<double> values) {
    if (values.isEmpty) return null;
    final sorted = List<double>.from(values)..sort();
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[mid];
    return (sorted[mid - 1] + sorted[mid]) / 2.0;
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
  static double _degToRad(double deg) => deg * pi / 180.0;
  static double _easeInOut(double t) => t * t * (3.0 - 2.0 * t);
  static double _easeOut(double t) => 1.0 - (1.0 - t) * (1.0 - t);
}

class _PhaseTargets {
  final double elbowDeg;
  final double upperArmDeg;
  final double kneeDeg;
  final double torsoLeanDeg;

  const _PhaseTargets({
    required this.elbowDeg,
    required this.upperArmDeg,
    required this.kneeDeg,
    required this.torsoLeanDeg,
  });
}
