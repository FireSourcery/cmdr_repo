class const AdcConfig(final double vAdcRef, final int adcMax) {
  static const AdcConfig adc5v = AdcConfig(5, 4095);

  @override
  bool operator ==(covariant AdcConfig other) => identical(this, other) || (other.vAdcRef == vAdcRef && other.adcMax == adcMax);

  @override
  int get hashCode => vAdcRef.hashCode ^ adcMax.hashCode;
}
