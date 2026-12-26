import 'package:arcform_ai/core/geometry/consistency_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ConsistencyCalculator', () {
    test('returns 100 for the first shot with no history', () {
      expect(ConsistencyCalculator.calculateConsistencyScore(162.0, const []), 100.0);
    });

    test('returns 100 when matching historical average exactly', () {
      expect(
        ConsistencyCalculator.calculateConsistencyScore(160.0, const [155.0, 165.0]),
        closeTo(100.0, 0.001),
      );
    });

    test('matches Gaussian decay at 10° and 20° deviations', () {
      expect(
        ConsistencyCalculator.calculateConsistencyScore(170.0, const [160.0]),
        closeTo(60.65, 0.05),
      );
      expect(
        ConsistencyCalculator.calculateConsistencyScore(180.0, const [160.0]),
        closeTo(13.53, 0.05),
      );
    });
  });
}
