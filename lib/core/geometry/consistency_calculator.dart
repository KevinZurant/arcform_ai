import 'dart:math';

/// Evaluates how repeatable a shot's release extension angle is relative to
/// recent history using a Gaussian similarity curve.
class ConsistencyCalculator {
  ConsistencyCalculator._();

  /// Returns a score in `[0, 100]`.
  ///
  /// - First shot (empty [historicalAngles]) establishes the baseline (`100.0`).
  /// - With default `sigma = 10.0°`: `10°` deviation ≈ `60.65`, `20°` ≈ `13.53`.
  static double calculateConsistencyScore(
    double currentAngle,
    List<double> historicalAngles, {
    double sigma = 10.0,
  }) {
    if (historicalAngles.isEmpty) return 100.0;
    final avg =
        historicalAngles.reduce((a, b) => a + b) / historicalAngles.length;
    final diff = (currentAngle - avg).abs();
    return 100.0 * exp(-(diff * diff) / (2.0 * sigma * sigma));
  }
}
