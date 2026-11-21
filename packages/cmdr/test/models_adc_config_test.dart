import 'package:cmdr/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins that the models convert through their own [AdcConfig], not shared statics.
void main() {
  test('VDivider scales by its AdcConfig; the default is the old 5 V / 4095', () {
    const divider = VDivider(0, 1); // no divider: volts at the pin
    expect(divider.voltsOf(4095), 5.0);
    const scaled = VDivider(0, 1, adcConfig: AdcConfig(3.3, 4095));
    expect(scaled.voltsOf(4095), closeTo(3.3, 1e-9));
  });

  test('two dividers differing only in AdcConfig are not equal', () {
    expect(const VDivider(0, 1) == const VDivider(0, 1, adcConfig: AdcConfig(3.3, 4095)), isFalse);
  });

  test('Thermistor converts through its AdcConfig, round-tripping an adcu', () {
    const thermistor = Thermistor(b: 4250, r0: 100000, rSeries: 100000);
    final celsius = thermistor.celsiusOf(2000);
    expect(thermistor.adcuOfCelsius(celsius), closeTo(2000, 1));

    const half = Thermistor(b: 4250, r0: 100000, rSeries: 100000, adcConfig: AdcConfig(5, 2047));
    expect(half.celsiusOf(1000), closeTo(celsius, .1)); // the same ratio reads the same temperature
  });
}
