import 'package:cmdr/widgets/time_chart/chart_controller.dart';
import 'package:cmdr/widgets/time_chart/chart_data.dart';
import 'package:cmdr/widgets/time_chart/time_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins the plot against data wider than the palette: colors cycle, never index out of range.
void main() {
  testWidgets('a loaded file with more lines than the palette renders with cycled colors', (tester) async {
    final controller = ChartController();
    addTearDown(controller.dispose);
    controller.chartData = ChartData.fromMap({
      'time': [0.0, 0.02],
      for (var i = 0; i < 10; i++) 'L$i': [1.0 * i, 2.0 * i],
    });

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TimeChart(chartController: controller))));

    expect(tester.takeException(), isNull);
    expect(find.byType(TimeChart), findsOneWidget);
  });
}
