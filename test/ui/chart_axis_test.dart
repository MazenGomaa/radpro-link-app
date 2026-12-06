import 'package:flutter_test/flutter_test.dart';
import 'package:radprolink/ui/chart_axis.dart';

void main() {
  test('niceStep gives 1/2/5 x 10^n for about 5 ticks', () {
    expect(niceStep(24.2), 5);
    expect(niceStep(1640), 500);
    expect(niceStep(9), 2);
    expect(niceStep(1), 0.2);
    expect(niceStep(0), 1);
  });

  test('niceMax rounds the peak up to a step', () {
    expect(niceMax(22), (25.0, 5.0));
    expect(niceMax(1490), (1500.0, 500.0));
    expect(niceMax(0), (1.0, 0.2));
  });

  test('onStep is true only on multiples (hides the extra min/max label)', () {
    expect(onStep(25, 5), isTrue);
    expect(onStep(24.2, 5), isFalse);
    expect(onStep(0.6000000001, 0.2), isTrue);
  });

  test('compactNumber keeps labels short', () {
    expect(compactNumber(0), '0');
    expect(compactNumber(25), '25');
    expect(compactNumber(2.5), '2.5');
    expect(compactNumber(1500), '1.5k');
    expect(compactNumber(12000), '12k');
    expect(compactNumber(2500000), '2.5M');
  });

  test('compactDose gives 2 significant digits', () {
    expect(compactDose(0), '0');
    expect(compactDose(0.0732), '0.073');
    expect(compactDose(1.46), '1.5');
    expect(compactDose(146), '146');
  });

  test('niceTimeStepMs picks a round step for about 4 labels', () {
    expect(niceTimeStepMs(60 * 1000), 15 * 1000);
    expect(niceTimeStepMs(21 * 3600 * 1000), 6 * 3600 * 1000);
    expect(niceTimeStepMs(10 * 60 * 1000), 5 * 60 * 1000);
  });
}
