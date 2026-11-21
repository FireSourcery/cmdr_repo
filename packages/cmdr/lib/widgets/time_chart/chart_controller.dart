import 'dart:collection';
import 'dart:math';

import 'package:async/async.dart';

import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';

import 'chart_style.dart';
import 'chart_data.dart';

/// TimeChartController
// notifies on every data update, caller handle selection update
class ChartController({
    List<ChartEntry>? chartEntries,
    var Duration updateInterval = const Duration(milliseconds: 20),
    final int samplesMax = 200, // e.g 100 samples at 10ms => 10s display
    final int entriesMax = kSelectionCountMax,
    var double? _yMin,
    var double? _yMax,
  }) with TimerNotifier, ChangeNotifier {
  this : assert(entriesMax <= kSelectionCountMax),
       chartEntries = chartEntries ?? [],
       _chartData = ChartData.zero(
         samplesMax: samplesMax,
         linesMax: entriesMax,
         lineNames: chartEntries?.map((e) => e.name),
       );

  static const int kSelectionCountMax = 8; // fixed 16 selections max

  @override
  void dispose() {
    stop();
    _entriesVersion.dispose();
    super.dispose();
  }

  /// line configs, data generators
  final List<ChartEntry> chartEntries;
  final ChartStyle style = const ChartStyleDefault();

  /// notifies when the entry set changes (add, replace, data load) - not on data ticks
  Listenable get entriesListenable => _entriesVersion;
  final ValueNotifier<int> _entriesVersion = ValueNotifier(0);

  // stop iteration before modifying
  void addEntry(ChartEntry entry) {
    stop();
    chartEntries.add(entry);
    chartData.addEntry(entry.name);
    _entriesVersion.value++;
    // notifyListeners();
    // start();
  }

  void replaceEntries(Iterable<ChartEntry> entries) {
    stop();
    (chartEntries..clear()).addAll(entries);
    _resetCapture();
    _entriesVersion.value++;
    // notifyListeners();
  }

  /// a fresh capture buffer for the current entries; loaded data may hold more lines than [entriesMax]
  void _resetCapture() {
    _chartData = ChartData.zero(samplesMax: samplesMax, linesMax: max(entriesMax, chartEntries.length), lineNames: chartEntries.map((e) => e.name));
    _isExternalData = false;
    stopwatch.reset();
  }

  // void replaceEntryAt(int index, ChartEntry entry) {
  //   stop();
  //   chartEntries[index] = entry;
  //   chartData.replaceEntryAt(index) = LineData(entry.name);
  //   notifyListeners();
  //   // start();
  // }

  /// view data. independent of data generators
  ChartData _chartData; // line data models, derive from entry, file storage
  bool _isExternalData = false; // assigned [chartData]: viewed raw and never appended to
  ChartData get chartData => _chartData;
  set chartData(ChartData value) {
    stop();
    _chartData = value;
    _isExternalData = true;
    // match chart entries, values getters disabled
    (chartEntries..clear()).addAll(_chartData.lineEntries.map((e) => ChartEntry(name: e.name, valueGetter: () => 0)));
    stopwatch.reset();
    _entriesVersion.value++;
    notifyListeners();
  }

  int get lineEntryCount => chartData.lineEntries.length;

  //  final ValueNotifier<double> timerNotifier = ValueNotifier(0);
  /// data update with generators
  void _updateData() {
    final remove = chartData.excessLength;
    chartData.updateTime(tValue, remove);
    for (final (index, entry) in chartEntries.indexed) {
      chartData.updateLine(index, entry.valueGetter().toDouble(), remove);
    }
  }

  // TimerNotifier timerNotifier = TimerNotifier();
  bool get isActive => _timer?.isActive ?? false;
  bool get isStopped => !isActive;

  void start() {
    if (_isExternalData) _resetCapture(); // loaded data is view-only
    hideTouchData();
    startPeriodic(updateInterval, _updateData);
  }

  void stop() {
    showTouchData();
    stopPeriodic();
  }

  /// view config
  bool get useNormalizedY => !_isExternalData; // capture normalized by [ChartEntry.normalRef]; loaded data raw, null axes autoscale

  double? get yMin => (useNormalizedY) ? -1.1 : _yMin;
  set yMin(double? value) {
    _yMin = value;
    // notifyListeners();
  }

  double? get yMax => (useNormalizedY) ? 1.1 : _yMax;
  set yMax(double? value) {
    _yMax = value;
    // notifyListeners();
  }

  double get tValue => stopwatch.elapsedMilliseconds / 1000;
  double get tMin => chartData.timeData.values.first;
  double get tMax => chartData.timeData.values.last;
  // double get tViewRange => ;
  // double get tSamplesRange => updateInterval.inSeconds * chartData.samplesMax * 1.0;

  List<FlSpot> _flSpotsViewOf(int index) => [...chartData.lineDataPoints(index).map((e) => FlSpot(e.x, e.y))];
  List<FlSpot> flSpotsViewNormalized(int index) => [...chartData.lineDataPoints(index).map((e) => FlSpot(e.x, e.y / chartEntries[index].normalRef))];

  List<FlSpot> flSpots(int index) {
    if (index >= chartData.lineEntries.length) return [];
    return (useNormalizedY) ? flSpotsViewNormalized(index) : _flSpotsViewOf(index);
  }

  /// Visual options
  /// todo visual options with notify
  FlDotData configDotData = const FlDotData(show: true);
  FlGridData configGridData = const FlGridData(show: true, drawVerticalLine: true, drawHorizontalLine: true);
  FlBorderData configBorderData = FlBorderData(show: false);

  LineTouchData touchData = const LineTouchData(enabled: false);

  /// stateless on stopped only
  LineTouchData get touchDataWhenStopped => isStopped ? touchDataBuilder() : const LineTouchData(enabled: false);

  LineTouchData touchDataBuilder() {
    return LineTouchData(
      enabled: true,
      handleBuiltInTouches: true,
      touchTooltipData: LineTouchTooltipData(
        // getTooltipColor: (touchedSpot) => style.tooltipColor ?? const ChartStyleDefault().tooltipColor,
        getTooltipItems: (touchedSpots) {
          return [
            // alternatively make the first entry time
            ...touchedSpots.map(_lineTooltipItem),
          ];
        },
        fitInsideVertically: true,
      ),
    );
  }

  LineTooltipItem? _lineTooltipItem(LineBarSpot e) {
    return LineTooltipItem(
      // chartEntries[e.barIndex].name, may point to removed entries
      // '${chartEntries[e.barIndex].name}: ${e.y.toStringAsFixed(3)}',
      '${chartEntries[e.barIndex].name}: ${chartData.lineEntries[e.barIndex].values[e.spotIndex].toStringAsFixed(3)}',
      TextStyle(color: style.legendColor(e.barIndex) ?? Colors.white),
      textAlign: TextAlign.left,
    );
  }

  void showTouchData({List<Color>? colors}) {
    touchData = touchDataBuilder();
    notifyListeners();
  }

  void hideTouchData() {
    touchData = const LineTouchData(enabled: false);
    notifyListeners();
  }

  void showDotData() {
    configDotData = FlDotData(checkToShowDot: configDotData.checkToShowDot, show: true);
    notifyListeners();
  }

  // Debug
  void addTestData() {
    final fnTimer = Stopwatch()..start();
    addEntry(ChartEntry(valueGetter: () => sin(fnTimer.elapsedMilliseconds / 1000), name: 'sine'));
    addEntry(ChartEntry(valueGetter: () => cos(fnTimer.elapsedMilliseconds / 1000), name: 'cosine'));
    yMax ??= 1.2;
    yMin ??= -1.2;
  }
}

// ChartEntry
// Chart Data Generator
class const ChartEntry({
    required final String name,
    required final ValueGetter<num> valueGetter,
    final Color? color, //override default
    final VoidCallback? onSelect,
    final int? preferredPrecision,
    final num normalRef = 1, // yRange
  }) {
  this : assert(normalRef != 0);

  // final T key;
}

abstract mixin class TimerNotifier() implements ChangeNotifier {
  Stopwatch stopwatch = Stopwatch();
  RestartableTimer? _timer;
  VoidCallback _callback = () {};

  // VoidCallback get _callback;
  // Duration get updateInterval;

  void _timerCallback() {
    _callback();
    notifyListeners();
    _timer!.reset();
  }

  @protected
  void startPeriodic(Duration updateInterval, VoidCallback callback) {
    stopwatch.start();
    _callback = callback;
    _timer = RestartableTimer(updateInterval, _timerCallback);
  }

  @protected
  void stopPeriodic() {
    _timer?.cancel();
    stopwatch.stop();
  }
}

// todo state
// sealed class ChartMode {
//   double? get yMin;
//   double? get yMax;
//   set yMin(double? value);
//   set yMax(double? value);
//   double get tMin;
//   double get tMax;
//   set tMin(double value);
//   set tMax(double value);

//   List<FlSpot> dataOf(int index);
//   void start();
//   void stop();
// }
