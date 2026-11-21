import 'package:cmdr/widgets/time_chart/chart_controller.dart';
import 'package:cmdr/widgets/time_chart/chart_data.dart';
import 'package:cmdr/widgets/time_chart/chart_legend.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pins that a legend entry reads as its name and value, and that a selectable one is reached and chosen from the keyboard.
void main() {
  testWidgets('an entry reads as its name and value; a selectable one is chosen from the keyboard', (tester) async {
    final tick = ValueNotifier(0);
    addTearDown(tick.dispose);
    final selected = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChartLegend(
            listenable: tick,
            entries: [
              ChartEntry(name: 'Speed', valueGetter: () => 12.5, onSelect: () => selected.add('Speed')),
              ChartEntry(name: 'Iq', valueGetter: () => 3),
            ],
          ),
        ),
      ),
    );

    expect(tester.getSemantics(find.text('Speed')), isSemantics(label: 'Speed\n12.5', isFocusable: true, hasTapAction: true));
    expect(tester.getSemantics(find.text('Iq')), isSemantics(label: 'Iq\n3.0', isFocusable: false, hasTapAction: false));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(selected, ['Speed']);
  });

  testWidgets('the rows follow a data load: the loaded names replace the stale ones', (tester) async {
    final controller = ChartController(chartEntries: [ChartEntry(name: 'Speed', valueGetter: () => 0)]);
    addTearDown(controller.dispose);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChartLegend.of(controller: controller))));
    expect(find.text('Speed'), findsOneWidget);

    controller.chartData = ChartData.fromMap({
      'time': [0.0, 0.02],
      'EMF A': [1.0, 2.0],
      'EMF B': [3.0, 4.0],
    });
    await tester.pump();

    expect(find.text('EMF A'), findsOneWidget);
    expect(find.text('EMF B'), findsOneWidget);
    expect(find.text('Speed'), findsNothing);
  });
}
