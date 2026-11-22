import 'package:cmdr/widgets/time_chart/chart_controller.dart';
import 'package:cmdr/widgets/time_chart/chart_data.dart';
import 'package:flutter_test/flutter_test.dart';

/// The controller owns its capture buffer; loaded data is view-only.
/// Start and reselect after a load begin a fresh capture at the controller's own sizes.
void main() {
  /// a saved chart as [ChartData.fromMap] receives it: 2 lines, 3 samples
  Map<String, List<dynamic>> loadedMap() => {
    'time': [0.0, 0.02, 0.04],
    'Speed': [0.0, 100.0, 200.0],
    'Iq': [0.5, 1.0, 1.5],
  };

  Map<String, List<dynamic>> wideMap(int lines) => {
    'time': [0.0, 0.02],
    for (var i = 0; i < lines; i++) 'L$i': [1.0 * i, 2.0 * i],
  };

  group('capture', () {
    testWidgets('values are viewed normalized by normalRef inside the fixed window', (tester) async {
      final controller = ChartController(chartEntries: [ChartEntry(name: 'Iq', valueGetter: () => 1, normalRef: 2)]);
      addTearDown(controller.dispose);

      controller.start();
      await tester.pump(controller.updateInterval);
      controller.stop();

      expect((controller.yMin, controller.yMax), (-1.1, 1.1));
      expect(controller.flSpots(0).last.y, 0.5);
    });
  });

  group('after a load', () {
    test('the data is viewed raw: axes autoscale, spots unscaled, and the entries serve each series\' last value', () {
      final controller = ChartController();
      addTearDown(controller.dispose);

      controller.chartData = ChartData.fromMap(loadedMap());

      expect(controller.mode, isA<FileMode>());
      expect((controller.yMin, controller.yMax), (null, null));
      expect(controller.flSpots(0).map((e) => e.y), [0.0, 100.0, 200.0]);
      expect(controller.chartEntries.map((e) => e.valueGetter()), [200.0, 1.5]); // the legend trails the file's final numbers
    });

    test('a file wider than the selection cap is viewed whole', () {
      final controller = ChartController(); // entriesMax 8
      addTearDown(controller.dispose);

      controller.chartData = ChartData.fromMap(wideMap(10));

      expect(controller.chartData.lineEntries, hasLength(10));
      expect(controller.chartEntries, hasLength(10));
    });

    testWidgets('start leaves the file view, re-applies the held live selection, and captures fresh', (tester) async {
      final controller = ChartController(chartEntries: [ChartEntry(name: 'Iq', valueGetter: () => 1, normalRef: 2)]);
      addTearDown(controller.dispose);
      controller.chartData = ChartData.fromMap(loadedMap());

      controller.start();
      await tester.pump(controller.updateInterval);
      controller.stop();

      expect(controller.mode, isA<CaptureMode>());
      expect(controller.chartEntries.map((e) => e.name), ['Iq']); // the selection held at load, not the loaded names
      expect(controller.chartData.lineEntries.map((e) => e.name), ['Iq']);
      expect(controller.chartData.timeData.values.first, 0.0); // the fresh buffer, not the loaded series
      expect(controller.chartData.timeData.values, hasLength(2)); // seed + one sample
      expect((controller.yMin, controller.yMax), (-1.1, 1.1)); // the capture view again
    });

    test('a second load keeps the selection held at the first', () {
      final controller = ChartController(chartEntries: [ChartEntry(name: 'Iq', valueGetter: () => 1)]);
      addTearDown(controller.dispose);

      controller.chartData = ChartData.fromMap(loadedMap());
      controller.chartData = ChartData.fromMap(wideMap(3));

      expect((controller.mode as FileMode).heldLive.map((e) => e.name), ['Iq']);
    });

    testWidgets("a reselect captures at the controller's sizes, not the loaded file's", (tester) async {
      final controller = ChartController(); // entriesMax 8, samplesMax 200
      addTearDown(controller.dispose);
      controller.chartData = ChartData.fromMap(loadedMap()); // 2 lines, 3 samples

      controller.replaceEntries([for (var i = 0; i < 8; i++) ChartEntry(name: 'L$i', valueGetter: () => i)]);
      controller.start();
      await tester.pump(controller.updateInterval);
      controller.stop();

      expect(controller.chartData.lineEntries, hasLength(8));
      expect(controller.chartData.lineEntries.map((e) => e.values), everyElement(hasLength(2)));
    });
  });
}
