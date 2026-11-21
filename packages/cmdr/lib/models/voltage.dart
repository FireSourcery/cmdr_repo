import 'package:struct_data/struct_data.dart';

import 'adc_config.dart';

class VDivider {
  const VDivider(this.r1, this.r2, {this.adcConfig = AdcConfig.adc5v});
  const VDivider.zero() : r1 = 0, r2 = 1, adcConfig = AdcConfig.adc5v;

  final int r1;
  final int r2;

  final AdcConfig adcConfig;

  double get voltsPerAdcu => (adcConfig.vAdcRef * (r1 + r2) / (adcConfig.adcMax * r2));

  num voltsOf(int adcu) => adcu * voltsPerAdcu;
  int adcuOf(num volts) => volts ~/ voltsPerAdcu;

  NumDataConversion? get conversion => NumDataScale(voltsPerAdcu).conversion;

  @override
  bool operator ==(covariant VDivider other) {
    if (identical(this, other)) return true;

    return other.r1 == r1 && other.r2 == r2 && other.adcConfig == adcConfig;
  }

  @override
  int get hashCode => r1.hashCode ^ r2.hashCode ^ adcConfig.hashCode;
}

class const VBattery(
  final double vEmpty, // v0
  final double vFull, // v100
) {
  double chargeOf(num volts) => (volts - vEmpty) / (vFull - vEmpty);
  // double chargeOfAdcu(int adcu) => adcu;
}
