import 'dart:math';

import '../models/shooting_hand.dart';
import '../models/shot_metrics.dart';
import 'geometry_math.dart';
import 'pose_point.dart';

/// Biomechanical joint targets for a single phase of a shooting archetype.
class ArchetypePhaseTargets {
  final double elbowDeg;
  final double upperArmDeg;
  final double kneeDeg;
  final double torsoLeanDeg;

  const ArchetypePhaseTargets({
    required this.elbowDeg,
    required this.upperArmDeg,
    required this.kneeDeg,
    required this.torsoLeanDeg,
  });
}

/// Copyright-safe shooting-style biomechanical template inspired by elite
/// shot mechanics (no trademarked player names in UI or metadata).
class ProShootingArchetype {
  final String id;
  final String nameEn;
  final String nameZh;
  final String shortLabelEn;
  final String shortLabelZh;
  final String styleTagEn;
  final String styleTagZh;
  final String taglineEn;
  final String taglineZh;
  final int accentColorHex;
  final ShotStyle preferredStyle;

  final double setElbowDeg;
  final double releaseElbowDeg;
  final double kneeBendDeg;
  final double torsoLeanDeg;
  final int releaseTempoMs;
  final double releaseHeightRatio;

  final ArchetypePhaseTargets gather;
  final ArchetypePhaseTargets setPoint;
  final ArchetypePhaseTargets release;
  final ArchetypePhaseTargets followThrough;

  const ProShootingArchetype({
    required this.id,
    required this.nameEn,
    required this.nameZh,
    required this.shortLabelEn,
    required this.shortLabelZh,
    required this.styleTagEn,
    required this.styleTagZh,
    required this.taglineEn,
    required this.taglineZh,
    required this.accentColorHex,
    required this.preferredStyle,
    required this.setElbowDeg,
    required this.releaseElbowDeg,
    required this.kneeBendDeg,
    required this.torsoLeanDeg,
    required this.releaseTempoMs,
    required this.releaseHeightRatio,
    required this.gather,
    required this.setPoint,
    required this.release,
    required this.followThrough,
  });

  String name(bool isZh) => isZh ? nameZh : nameEn;
  String shortLabel(bool isZh) => isZh ? shortLabelZh : shortLabelEn;
  String styleTag(bool isZh) => isZh ? styleTagZh : styleTagEn;
  String tagline(bool isZh) => isZh ? taglineZh : taglineEn;
}

/// Single comparison row for the 4-axis breakdown bars in the Hero Match Card.
class ArchetypeAxisComparison {
  final String key;
  final String userValueText;
  final String targetValueText;
  final double similarity01;
  final String deltaText;

  const ArchetypeAxisComparison({
    required this.key,
    required this.userValueText,
    required this.targetValueText,
    required this.similarity01,
    required this.deltaText,
  });
}

/// Actionable single-change tip projected to raise similarity toward the archetype.
class ArchetypeUnlockTip {
  final String axisKey;
  final double deltaDegOrMs;
  final int projectedMatchPercent;
  final String tipEn;
  final String tipZh;

  const ArchetypeUnlockTip({
    required this.axisKey,
    required this.deltaDegOrMs,
    required this.projectedMatchPercent,
    required this.tipEn,
    required this.tipZh,
  });

  String tip(bool isZh) => isZh ? tipZh : tipEn;
}

/// Scored comparison result for one [ProShootingArchetype].
class ArchetypeMatchResult {
  final ProShootingArchetype archetype;
  final int similarityPercent;
  final List<ArchetypeAxisComparison> axes;
  final ArchetypeUnlockTip unlockTip;

  const ArchetypeMatchResult({
    required this.archetype,
    required this.similarityPercent,
    required this.axes,
    required this.unlockTip,
  });
}

/// Full ranked archetype comparison report for a single analyzed shot.
class ArchetypeMatchReport {
  final List<ArchetypeMatchResult> ranked;
  final double? releaseHeightRatio;

  const ArchetypeMatchReport({
    required this.ranked,
    this.releaseHeightRatio,
  });

  ArchetypeMatchResult get topMatch => ranked.first;

  ArchetypeMatchResult byId(String id) {
    return ranked.firstWhere(
      (r) => r.archetype.id == id,
      orElse: () => topMatch,
    );
  }

  Map<String, dynamic> toPromptJson() {
    final top = topMatch;
    return <String, dynamic>{
      'topArchetypeId': top.archetype.id,
      'topArchetypeName': top.archetype.nameEn,
      'styleTag': top.archetype.styleTagEn,
      'similarityPercent': top.similarityPercent,
      'releaseHeightRatio': releaseHeightRatio,
      'topUnlockTip': top.unlockTip.tipEn,
      'projectedMatchPercent': top.unlockTip.projectedMatchPercent,
      'runnerUp': ranked.length > 1
          ? <String, dynamic>{
              'id': ranked[1].archetype.id,
              'name': ranked[1].archetype.nameEn,
              'similarityPercent': ranked[1].similarityPercent,
            }
          : null,
    };
  }
}

/// Pure-Dart biomechanical matcher that scores a shot against 6 distinct
/// copyright-safe shooting archetypes and identifies the #1 unlock adjustment.
class ProArchetypeMatcher {
  ProArchetypeMatcher._();

  static const ProShootingArchetype quickReleaseSniper = ProShootingArchetype(
    id: 'quick_release_sniper',
    nameEn: 'Quick-Release Sniper',
    nameZh: '极速一段式射手',
    shortLabelEn: 'QUICK-REL',
    shortLabelZh: '极速一段',
    styleTagEn: 'ULTRA-FAST 1-MOTION',
    styleTagZh: '极速一段式',
    taglineEn: 'Low-dip compact pocket built to fire before closeouts arrive.',
    taglineZh: '紧凑蓄力口袋 + 闪电出手节奏，专为迎着扑防快速出手而生。',
    accentColorHex: 0xFF38BDF8,
    preferredStyle: ShotStyle.oneMotion,
    setElbowDeg: 88.0,
    releaseElbowDeg: 164.0,
    kneeBendDeg: 132.0,
    torsoLeanDeg: 7.0,
    releaseTempoMs: 260,
    releaseHeightRatio: 0.78,
    gather: ArchetypePhaseTargets(
      elbowDeg: 108.0,
      upperArmDeg: 36.0,
      kneeDeg: 130.0,
      torsoLeanDeg: 10.0,
    ),
    setPoint: ArchetypePhaseTargets(
      elbowDeg: 88.0,
      upperArmDeg: -10.0,
      kneeDeg: 132.0,
      torsoLeanDeg: 7.0,
    ),
    release: ArchetypePhaseTargets(
      elbowDeg: 164.0,
      upperArmDeg: -56.0,
      kneeDeg: 172.0,
      torsoLeanDeg: 6.0,
    ),
    followThrough: ArchetypePhaseTargets(
      elbowDeg: 160.0,
      upperArmDeg: -52.0,
      kneeDeg: 170.0,
      torsoLeanDeg: 6.0,
    ),
  );

  static const ProShootingArchetype textbookCatchShoot = ProShootingArchetype(
    id: 'textbook_catch_shoot',
    nameEn: 'Textbook Catch & Shoot',
    nameZh: '教科书接球投',
    shortLabelEn: 'TEXTBOOK',
    shortLabelZh: '教科书式',
    styleTagEn: 'BALANCED 1-MOTION',
    styleTagZh: '标准一段式',
    taglineEn: 'Symmetric L-pocket, stacked elbow, and clean vertical finish.',
    taglineZh: '黄金 L 型肘部口袋与垂直随球伸展，稳定度和容错率拉满。',
    accentColorHex: 0xFF00E5A0,
    preferredStyle: ShotStyle.oneMotion,
    setElbowDeg: 94.0,
    releaseElbowDeg: 168.0,
    kneeBendDeg: 128.0,
    torsoLeanDeg: 4.0,
    releaseTempoMs: 340,
    releaseHeightRatio: 0.90,
    gather: ArchetypePhaseTargets(
      elbowDeg: 112.0,
      upperArmDeg: 38.0,
      kneeDeg: 126.0,
      torsoLeanDeg: 10.0,
    ),
    setPoint: ArchetypePhaseTargets(
      elbowDeg: 94.0,
      upperArmDeg: -14.0,
      kneeDeg: 128.0,
      torsoLeanDeg: 6.0,
    ),
    release: ArchetypePhaseTargets(
      elbowDeg: 168.0,
      upperArmDeg: -62.0,
      kneeDeg: 173.0,
      torsoLeanDeg: 4.0,
    ),
    followThrough: ArchetypePhaseTargets(
      elbowDeg: 164.0,
      upperArmDeg: -58.0,
      kneeDeg: 170.0,
      torsoLeanDeg: 5.0,
    ),
  );

  static const ProShootingArchetype deepRangeOneMotion = ProShootingArchetype(
    id: 'deep_range_one_motion',
    nameEn: 'Deep-Range 1-Motion',
    nameZh: '超远一段式炮台',
    shortLabelEn: 'DEEP RANGE',
    shortLabelZh: '超远炮台',
    styleTagEn: 'EXPLOSIVE 1-MOTION',
    styleTagZh: '爆发一段式',
    taglineEn: 'Deep hip load feeding effortless full extension from beyond the arc.',
    taglineZh: '深屈膝蓄力传导至充分伸肘，轻松把射程拉出三分线两步。',
    accentColorHex: 0xFFFF5C1A,
    preferredStyle: ShotStyle.oneMotion,
    setElbowDeg: 84.0,
    releaseElbowDeg: 172.0,
    kneeBendDeg: 120.0,
    torsoLeanDeg: 9.0,
    releaseTempoMs: 300,
    releaseHeightRatio: 0.84,
    gather: ArchetypePhaseTargets(
      elbowDeg: 106.0,
      upperArmDeg: 40.0,
      kneeDeg: 118.0,
      torsoLeanDeg: 11.0,
    ),
    setPoint: ArchetypePhaseTargets(
      elbowDeg: 84.0,
      upperArmDeg: -8.0,
      kneeDeg: 120.0,
      torsoLeanDeg: 9.0,
    ),
    release: ArchetypePhaseTargets(
      elbowDeg: 172.0,
      upperArmDeg: -58.0,
      kneeDeg: 174.0,
      torsoLeanDeg: 7.0,
    ),
    followThrough: ArchetypePhaseTargets(
      elbowDeg: 168.0,
      upperArmDeg: -54.0,
      kneeDeg: 171.0,
      torsoLeanDeg: 7.0,
    ),
  );

  static const ProShootingArchetype fluidMidrange = ProShootingArchetype(
    id: 'fluid_midrange',
    nameEn: 'Fluid Mid-Range',
    nameZh: '丝滑中投大师',
    shortLabelEn: 'MID-RANGE',
    shortLabelZh: '丝滑中投',
    styleTagEn: 'SMOOTH 2-MOTION',
    styleTagZh: '丝滑二段式',
    taglineEn: 'Poised pause at the brow with velvety touch off the dribble.',
    taglineZh: '眉眼高位短暂蓄停，运球急停节奏丝滑、中距离杀伤力极强。',
    accentColorHex: 0xFFF59E0B,
    preferredStyle: ShotStyle.twoMotion,
    setElbowDeg: 92.0,
    releaseElbowDeg: 166.0,
    kneeBendDeg: 134.0,
    torsoLeanDeg: 5.0,
    releaseTempoMs: 470,
    releaseHeightRatio: 0.96,
    gather: ArchetypePhaseTargets(
      elbowDeg: 114.0,
      upperArmDeg: 36.0,
      kneeDeg: 132.0,
      torsoLeanDeg: 9.0,
    ),
    setPoint: ArchetypePhaseTargets(
      elbowDeg: 92.0,
      upperArmDeg: -18.0,
      kneeDeg: 134.0,
      torsoLeanDeg: 5.0,
    ),
    release: ArchetypePhaseTargets(
      elbowDeg: 166.0,
      upperArmDeg: -66.0,
      kneeDeg: 172.0,
      torsoLeanDeg: 4.0,
    ),
    followThrough: ArchetypePhaseTargets(
      elbowDeg: 162.0,
      upperArmDeg: -62.0,
      kneeDeg: 169.0,
      torsoLeanDeg: 5.0,
    ),
  );

  static const ProShootingArchetype highApexClassic = ProShootingArchetype(
    id: 'high_apex_classic',
    nameEn: 'High-Apex Classic',
    nameZh: '经典高点二段式',
    shortLabelEn: 'HIGH-APEX',
    shortLabelZh: '高点二段',
    styleTagEn: 'CLASSIC 2-MOTION',
    styleTagZh: '经典二段式',
    taglineEn: 'Jump-first separation with a hang-time release over tight contests.',
    taglineZh: '先起跳再举球出手的滞空风格，面对贴防也能强行创造出手空间。',
    accentColorHex: 0xFFA855F7,
    preferredStyle: ShotStyle.twoMotion,
    setElbowDeg: 98.0,
    releaseElbowDeg: 162.0,
    kneeBendDeg: 126.0,
    torsoLeanDeg: 8.0,
    releaseTempoMs: 560,
    releaseHeightRatio: 1.04,
    gather: ArchetypePhaseTargets(
      elbowDeg: 116.0,
      upperArmDeg: 34.0,
      kneeDeg: 124.0,
      torsoLeanDeg: 10.0,
    ),
    setPoint: ArchetypePhaseTargets(
      elbowDeg: 98.0,
      upperArmDeg: -24.0,
      kneeDeg: 126.0,
      torsoLeanDeg: 7.0,
    ),
    release: ArchetypePhaseTargets(
      elbowDeg: 162.0,
      upperArmDeg: -72.0,
      kneeDeg: 171.0,
      torsoLeanDeg: 8.0,
    ),
    followThrough: ArchetypePhaseTargets(
      elbowDeg: 158.0,
      upperArmDeg: -68.0,
      kneeDeg: 168.0,
      torsoLeanDeg: 8.0,
    ),
  );

  static const ProShootingArchetype elevatedRelease = ProShootingArchetype(
    id: 'elevated_release',
    nameEn: 'Elevated Sniper',
    nameZh: '干拔高出手点',
    shortLabelEn: 'ELEVATED',
    shortLabelZh: '高点干拔',
    styleTagEn: 'HIGH-POINT 2-MOTION',
    styleTagZh: '超高点二段',
    taglineEn: 'Overhead launch angle and tall finish designed to shoot over length.',
    taglineZh: '超高出手点搭配近乎垂直的大臂伸展，天生自带防封盖属性。',
    accentColorHex: 0xFFEC4899,
    preferredStyle: ShotStyle.twoMotion,
    setElbowDeg: 104.0,
    releaseElbowDeg: 173.0,
    kneeBendDeg: 138.0,
    torsoLeanDeg: 4.0,
    releaseTempoMs: 490,
    releaseHeightRatio: 1.12,
    gather: ArchetypePhaseTargets(
      elbowDeg: 118.0,
      upperArmDeg: 34.0,
      kneeDeg: 136.0,
      torsoLeanDeg: 8.0,
    ),
    setPoint: ArchetypePhaseTargets(
      elbowDeg: 104.0,
      upperArmDeg: -26.0,
      kneeDeg: 138.0,
      torsoLeanDeg: 4.0,
    ),
    release: ArchetypePhaseTargets(
      elbowDeg: 173.0,
      upperArmDeg: -76.0,
      kneeDeg: 175.0,
      torsoLeanDeg: 3.0,
    ),
    followThrough: ArchetypePhaseTargets(
      elbowDeg: 169.0,
      upperArmDeg: -72.0,
      kneeDeg: 172.0,
      torsoLeanDeg: 4.0,
    ),
  );

  static const List<ProShootingArchetype> archetypes = [
    quickReleaseSniper,
    textbookCatchShoot,
    deepRangeOneMotion,
    fluidMidrange,
    highApexClassic,
    elevatedRelease,
  ];

  static ProShootingArchetype byId(String? id) {
    if (id == null) return textbookCatchShoot;
    for (final arch in archetypes) {
      if (arch.id == id) return arch;
    }
    return textbookCatchShoot;
  }

  /// Measures `(shoulder.y - wrist.y) / medianTorsoLen` at the release frame.
  /// Returns `null` if required landmarks are missing.
  static double? measureReleaseHeightRatio(
    List<PoseFrame> frames,
    ShotMetrics metrics,
    ShootingHand hand,
  ) {
    if (frames.isEmpty) return null;
    final isRight = hand == ShootingHand.right;
    final shoulderId =
        isRight ? PoseLandmarkId.rightShoulder : PoseLandmarkId.leftShoulder;
    final wristId =
        isRight ? PoseLandmarkId.rightWrist : PoseLandmarkId.leftWrist;
    final hipId = isRight ? PoseLandmarkId.rightHip : PoseLandmarkId.leftHip;
    final oppShoulderId =
        isRight ? PoseLandmarkId.leftShoulder : PoseLandmarkId.rightShoulder;
    final oppHipId = isRight ? PoseLandmarkId.leftHip : PoseLandmarkId.rightHip;

    final relFrame = frames[metrics.releaseIndex.clamp(0, frames.length - 1)];
    final shoulder = relFrame[shoulderId];
    final wrist = relFrame[wristId];
    if (!GeometryMath.isVisible(shoulder) || !GeometryMath.isVisible(wrist)) {
      return null;
    }

    final torsos = <double>[];
    for (final frame in frames) {
      final t = _distanceIfVisible(frame[shoulderId], frame[hipId]) ??
          _distanceIfVisible(frame[oppShoulderId], frame[oppHipId]);
      if (t != null) torsos.add(t);
    }
    final torsoLen = _median(torsos);
    if (torsoLen == null || torsoLen <= 0) return null;

    final ratio = (shoulder!.y - wrist!.y) / torsoLen;
    return ratio.clamp(0.2, 1.5);
  }

  /// Scores [metrics] + [frames] against all 6 archetypes and returns them
  /// sorted descending by similarity percentage.
  static ArchetypeMatchReport match({
    required ShotMetrics metrics,
    required List<PoseFrame> frames,
    required ShootingHand hand,
  }) {
    final releaseHeightRatio =
        metrics.releaseHeightRatio ?? measureReleaseHeightRatio(frames, metrics, hand);

    final indexed = <_IndexedMatch>[];
    for (var i = 0; i < archetypes.length; i++) {
      final arch = archetypes[i];
      final result = _scoreArchetype(
        archetype: arch,
        metrics: metrics,
        releaseHeightRatio: releaseHeightRatio,
      );
      indexed.add(_IndexedMatch(order: i, result: result));
    }

    indexed.sort((a, b) {
      final cmp = b.result.similarityPercent.compareTo(a.result.similarityPercent);
      return cmp != 0 ? cmp : a.order.compareTo(b.order);
    });

    return ArchetypeMatchReport(
      ranked: indexed.map((item) => item.result).toList(),
      releaseHeightRatio: releaseHeightRatio,
    );
  }

  static ArchetypeMatchResult _scoreArchetype({
    required ProShootingArchetype archetype,
    required ShotMetrics metrics,
    required double? releaseHeightRatio,
  }) {
    final setSim = _gaussian(metrics.setElbowAngle - archetype.setElbowDeg, 18.0);
    final relSim =
        _gaussian(metrics.releaseExtensionAngle - archetype.releaseElbowDeg, 16.0);
    final tempoSim = metrics.releaseTempoMs > 0
        ? _gaussian(
            (metrics.releaseTempoMs - archetype.releaseTempoMs).toDouble(),
            140.0,
          )
        : null;
    final heightSim = releaseHeightRatio != null
        ? _gaussian(releaseHeightRatio - archetype.releaseHeightRatio, 0.24)
        : null;
    final kneeSim = metrics.kneeBendAngle != null
        ? _gaussian(metrics.kneeBendAngle! - archetype.kneeBendDeg, 22.0)
        : null;
    final leanSim = metrics.torsoLeanAngle != null
        ? _gaussian(metrics.torsoLeanAngle! - archetype.torsoLeanDeg, 10.0)
        : null;

    var weightedSum = setSim * 25.0 + relSim * 25.0;
    var totalWeight = 50.0;

    if (tempoSim != null) {
      weightedSum += tempoSim * 20.0;
      totalWeight += 20.0;
    }
    if (heightSim != null) {
      weightedSum += heightSim * 15.0;
      totalWeight += 15.0;
    }
    if (kneeSim != null) {
      weightedSum += kneeSim * 10.0;
      totalWeight += 10.0;
    }
    if (leanSim != null) {
      weightedSum += leanSim * 5.0;
      totalWeight += 5.0;
    }

    var styleBonus = 0.0;
    if (metrics.shotStyle != ShotStyle.unknown) {
      styleBonus =
          metrics.shotStyle == archetype.preferredStyle ? 3.0 : -4.0;
    }

    final rawScore = (weightedSum / totalWeight) * 100.0 + styleBonus;
    final similarityPercent = rawScore.round().clamp(42, 99);

    final axes = <ArchetypeAxisComparison>[
      ArchetypeAxisComparison(
        key: 'setPocket',
        userValueText: '${metrics.setElbowAngle.toStringAsFixed(0)}°',
        targetValueText: '${archetype.setElbowDeg.toStringAsFixed(0)}°',
        similarity01: setSim,
        deltaText: _signedDegDelta(metrics.setElbowAngle - archetype.setElbowDeg),
      ),
      ArchetypeAxisComparison(
        key: 'releaseExt',
        userValueText: '${metrics.releaseExtensionAngle.toStringAsFixed(0)}°',
        targetValueText: '${archetype.releaseElbowDeg.toStringAsFixed(0)}°',
        similarity01: relSim,
        deltaText: _signedDegDelta(
          metrics.releaseExtensionAngle - archetype.releaseElbowDeg,
        ),
      ),
      ArchetypeAxisComparison(
        key: 'kneeDrive',
        userValueText: metrics.kneeBendAngle != null
            ? '${metrics.kneeBendAngle!.toStringAsFixed(0)}°'
            : '--',
        targetValueText: '${archetype.kneeBendDeg.toStringAsFixed(0)}°',
        similarity01: kneeSim ?? 0.5,
        deltaText: metrics.kneeBendAngle != null
            ? _signedDegDelta(metrics.kneeBendAngle! - archetype.kneeBendDeg)
            : '--',
      ),
      ArchetypeAxisComparison(
        key: 'tempo',
        userValueText: metrics.releaseTempoMs > 0
            ? '${metrics.releaseTempoMs}ms'
            : '--',
        targetValueText: '${archetype.releaseTempoMs}ms',
        similarity01: tempoSim ?? 0.5,
        deltaText: metrics.releaseTempoMs > 0
            ? _signedMsDelta(metrics.releaseTempoMs - archetype.releaseTempoMs)
            : '--',
      ),
    ];

    final unlockTip = _buildUnlockTip(
      archetype: archetype,
      metrics: metrics,
      setSim: setSim,
      relSim: relSim,
      tempoSim: tempoSim,
      kneeSim: kneeSim,
      weightedSum: weightedSum,
      totalWeight: totalWeight,
      styleBonus: styleBonus,
      currentPercent: similarityPercent,
    );

    return ArchetypeMatchResult(
      archetype: archetype,
      similarityPercent: similarityPercent,
      axes: axes,
      unlockTip: unlockTip,
    );
  }

  static ArchetypeUnlockTip _buildUnlockTip({
    required ProShootingArchetype archetype,
    required ShotMetrics metrics,
    required double setSim,
    required double relSim,
    required double? tempoSim,
    required double? kneeSim,
    required double weightedSum,
    required double totalWeight,
    required double styleBonus,
    required int currentPercent,
  }) {
    final candidates = <_AxisCandidate>[
      _AxisCandidate(key: 'setPocket', sim: setSim, weight: 25.0),
      _AxisCandidate(key: 'releaseExt', sim: relSim, weight: 25.0),
      if (tempoSim != null)
        _AxisCandidate(key: 'tempo', sim: tempoSim, weight: 20.0),
      if (kneeSim != null)
        _AxisCandidate(key: 'kneeDrive', sim: kneeSim, weight: 10.0),
    ];

    candidates.sort((a, b) => a.sim.compareTo(b.sim));
    final weakest = candidates.first;

    final improvedSum = weightedSum + (1.0 - weakest.sim) * weakest.weight;
    final rawProjected = ((improvedSum / totalWeight) * 100.0 + styleBonus).round();
    final projected = currentPercent >= 99
        ? 99
        : max(currentPercent + 1, rawProjected.clamp(currentPercent, 99));

    switch (weakest.key) {
      case 'setPocket':
        final delta = metrics.setElbowAngle - archetype.setElbowDeg;
        final absDelta = delta.abs().round();
        final open = delta < 0;
        return ArchetypeUnlockTip(
          axisKey: 'setPocket',
          deltaDegOrMs: delta,
          projectedMatchPercent: projected,
          tipEn: absDelta <= 3
              ? 'Hold your set pocket right near ${archetype.setElbowDeg.round()}° to reach $projected%.'
              : '${open ? 'Open' : 'Tuck'} your set elbow ~$absDelta° toward ${archetype.setElbowDeg.round()}° to hit $projected%.',
          tipZh: absDelta <= 3
              ? '保持举球肘角稳定在 ${archetype.setElbowDeg.round()}° 附近，匹配度可达 $projected%。'
              : '举球肘角${open ? '打开' : '收紧'}约 $absDelta°（目标 ${archetype.setElbowDeg.round()}°），匹配度可升至 $projected%。',
        );
      case 'releaseExt':
        final delta = metrics.releaseExtensionAngle - archetype.releaseElbowDeg;
        final absDelta = delta.abs().round();
        final more = delta < 0;
        return ArchetypeUnlockTip(
          axisKey: 'releaseExt',
          deltaDegOrMs: delta,
          projectedMatchPercent: projected,
          tipEn: absDelta <= 3
              ? 'Keep snapping through to ${archetype.releaseElbowDeg.round()}° at release to lock in $projected%.'
              : '${more ? 'Extend' : 'Relax'} release elbow ~$absDelta° toward ${archetype.releaseElbowDeg.round()}° to hit $projected%.',
          tipZh: absDelta <= 3
              ? '保持出手伸肘稳定在 ${archetype.releaseElbowDeg.round()}° 附近，即可稳住 $projected%。'
              : '出手伸肘${more ? '再充分伸展' : '略微放松'}约 $absDelta°（目标 ${archetype.releaseElbowDeg.round()}°），匹配度可升至 $projected%。',
        );
      case 'tempo':
        final delta = (metrics.releaseTempoMs - archetype.releaseTempoMs).toDouble();
        final absDelta = delta.abs().round();
        final faster = delta > 0;
        return ArchetypeUnlockTip(
          axisKey: 'tempo',
          deltaDegOrMs: delta,
          projectedMatchPercent: projected,
          tipEn: absDelta <= 25
              ? 'Lock your set-to-release tempo near ${archetype.releaseTempoMs}ms for $projected%.'
              : '${faster ? 'Quicken' : 'Smooth out'} release tempo by ~${absDelta}ms toward ${archetype.releaseTempoMs}ms to hit $projected%.',
          tipZh: absDelta <= 25
              ? '保持蓄力到出手节奏接近 ${archetype.releaseTempoMs}ms，匹配度可达 $projected%。'
              : '出手节奏${faster ? '再加快' : '稍作停顿'}约 ${absDelta}ms（目标 ${archetype.releaseTempoMs}ms），匹配度可升至 $projected%。',
        );
      default:
        final knee = metrics.kneeBendAngle ?? archetype.kneeBendDeg;
        final delta = knee - archetype.kneeBendDeg;
        final absDelta = delta.abs().round();
        final deeper = delta > 0;
        return ArchetypeUnlockTip(
          axisKey: 'kneeDrive',
          deltaDegOrMs: delta,
          projectedMatchPercent: projected,
          tipEn: absDelta <= 3
              ? 'Keep your knee load near ${archetype.kneeBendDeg.round()}° to reach $projected%.'
              : '${deeper ? 'Load knees deeper' : 'Stay taller'} by ~$absDelta° toward ${archetype.kneeBendDeg.round()}° to hit $projected%.',
          tipZh: absDelta <= 3
              ? '保持屈膝蓄力在 ${archetype.kneeBendDeg.round()}° 附近，匹配度可达 $projected%。'
              : '屈膝蓄力${deeper ? '再下沉' : '再轻快'}约 $absDelta°（目标 ${archetype.kneeBendDeg.round()}°），匹配度可升至 $projected%。',
        );
    }
  }

  static double _gaussian(double diff, double sigma) =>
      exp(-(diff * diff) / (2.0 * sigma * sigma));

  static String _signedDegDelta(double delta) {
    final rounded = delta.round();
    if (rounded == 0) return '0°';
    return '${rounded > 0 ? '+' : ''}$rounded°';
  }

  static String _signedMsDelta(int delta) {
    if (delta == 0) return '0ms';
    return '${delta > 0 ? '+' : ''}${delta}ms';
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
}

class _IndexedMatch {
  final int order;
  final ArchetypeMatchResult result;

  const _IndexedMatch({required this.order, required this.result});
}

class _AxisCandidate {
  final String key;
  final double sim;
  final double weight;

  const _AxisCandidate({
    required this.key,
    required this.sim,
    required this.weight,
  });
}
