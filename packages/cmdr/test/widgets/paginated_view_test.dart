import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cmdr/widgets.dart';

void main() {
  testWidgets('PaginatedView disposes its page and tab controllers', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PaginatedView(children: [Text('page 1'), Text('page 2')])),
      ),
    );
    final PageController pageController = tester.widget<PageView>(find.byType(PageView)).controller!;
    final TabController tabController = tester.widget<TabPageSelector>(find.byType(TabPageSelector)).controller!;

    await tester.pumpWidget(const SizedBox());

    expect(() => ChangeNotifier.debugAssertNotDisposed(pageController), throwsFlutterError);
    expect(() => ChangeNotifier.debugAssertNotDisposed(tabController), throwsFlutterError);
  });

  group('its arrows', () {
    Future<void> pumpPages(WidgetTester tester, int count) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PaginatedView(children: [for (var i = 1; i <= count; i++) Text('page $i')])),
        ),
      );
    }

    bool isEnabled(WidgetTester tester, String tooltip) =>
        tester.widget<IconButton>(find.widgetWithIcon(IconButton, tooltip == 'Next page' ? Icons.arrow_right_rounded : Icons.arrow_left_rounded)).onPressed != null;

    testWidgets('the next arrow shows page 2', (tester) async {
      await pumpPages(tester, 3);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.text('page 2'), findsOneWidget);
      expect(find.text('page 1'), findsNothing);
    });

    testWidgets('the previous arrow is disabled on the first page, the next on the last', (tester) async {
      await pumpPages(tester, 2);
      expect(isEnabled(tester, 'Previous page'), isFalse);
      expect(isEnabled(tester, 'Next page'), isTrue);

      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(isEnabled(tester, 'Previous page'), isTrue);
      expect(isEnabled(tester, 'Next page'), isFalse);
    });

    testWidgets('a page change keeps the focus of a field outside the view, and takes it from one inside', (tester) async {
      final outside = FocusNode();
      final inside = FocusNode();
      addTearDown(outside.dispose);
      addTearDown(inside.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TextField(focusNode: outside),
                Expanded(child: PaginatedView(children: [TextField(focusNode: inside), const Text('page 2')])),
              ],
            ),
          ),
        ),
      );
      outside.requestFocus();
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(outside.hasFocus, isTrue);

      await tester.tap(find.byTooltip('Previous page'));
      await tester.pumpAndSettle();
      inside.requestFocus();
      await tester.pump();
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(inside.hasFocus, isFalse);
    });

    testWidgets('one page disables both', (tester) async {
      await pumpPages(tester, 1);
      expect(isEnabled(tester, 'Previous page'), isFalse);
      expect(isEnabled(tester, 'Next page'), isFalse);
    });

    testWidgets('they sit at the left and right ends, beside the pages', (tester) async {
      await pumpPages(tester, 2);
      final view = tester.getRect(find.byType(PaginatedView));
      final pages = tester.getRect(find.byType(PageView));
      final previous = tester.getRect(find.widgetWithIcon(IconButton, Icons.arrow_left_rounded));
      final next = tester.getRect(find.widgetWithIcon(IconButton, Icons.arrow_right_rounded));
      expect((previous.left, next.right), (view.left, view.right));
      expect((previous.right <= pages.left, pages.right <= next.left), (true, true));
    });

    testWidgets('Tab visits the page before the next arrow, wherever the page puts its field', (tester) async {
      final field = FocusNode();
      addTearDown(field.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PaginatedView(children: [Align(alignment: Alignment.bottomCenter, child: TextField(focusNode: field)), const Text('page 2')]),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(field.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<IconButton>()?.tooltip, 'Next page');
    });
  });
}
