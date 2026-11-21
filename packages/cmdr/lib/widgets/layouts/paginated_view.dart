import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class const PaginatedView({required final List<Widget> children, super.key}) extends StatefulWidget {
  @override
  State<PaginatedView> createState() => _PaginatedViewState();
}

class _PaginatedViewState() extends State<PaginatedView> with SingleTickerProviderStateMixin {
  final PageController _pageViewController = PageController();
  final FocusNode _pagesFocus = FocusNode(canRequestFocus: false, skipTraversal: true); // hasFocus while a descendant has it
  late final TabController _tabController = TabController(length: widget.children.length, vsync: this);

  void _handlePageViewChanged(int currentPageIndex) {
    _tabController.index = currentPageIndex;
    if (_pagesFocus.hasFocus) primaryFocus?.unfocus(); // focus inside leaves with its page, kept alive offscreen: a held lever lets go
    // if (!_isOnDesktopAndWeb) return;

    // setState(() {
    //   _currentPageIndex = currentPageIndex;
    // });
  }

  void _showPage(int index) => _pageViewController.animateToPage(index, duration: kTabScrollDuration, curve: Curves.ease);

  /// The arrow to the page [step] away from the shown one, disabled where there is none: one page disables both.
  Widget _stepButton(int step, IconData icon, String tooltip) {
    return ListenableBuilder(
      listenable: _tabController,
      builder: (context, _) => IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        onPressed: switch (_tabController.index + step) {
          final page when 0 <= page && page < _tabController.length => () => _showPage(page),
          _ => null,
        },
        icon: Icon(icon, size: 32.0),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(), // left to right; in reading order a centred arrow can precede a field low on the page
      child: Row(
        children: <Widget>[
          _stepButton(-1, Icons.arrow_left_rounded, 'Previous page'),
          Expanded(
            child: Column(
              // alignment: Alignment.bottomCenter,
              children: <Widget>[
                Expanded(
                  child: FocusTraversalGroup(
                    child: Focus(
                      focusNode: _pagesFocus,
                      child: PageView(scrollBehavior: const _DefaultScrollBehavior(), controller: _pageViewController, onPageChanged: _handlePageViewChanged, children: widget.children),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Center(
                  child: TabPageSelector(controller: _tabController, color: colorScheme.surface, selectedColor: colorScheme.primary),
                ),
              ],
            ),
          ),
          _stepButton(1, Icons.arrow_right_rounded, 'Next page'),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _pageViewController.dispose();
    _pagesFocus.dispose();
    super.dispose();
  }
}

class const _DefaultScrollBehavior() extends MaterialScrollBehavior {
  // Override behavior methods and getters like dragDevices
  @override
  Set<PointerDeviceKind> get dragDevices => {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.trackpad};
}

/// The page arrows and dots of a [PaginatedView]. An arrow is disabled at its end, so one page disables both.
class const PageIndicator({required final TabController tabController, required final ValueChanged<int> onPageSelected, super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: tabController,
      builder: (context, _) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          IconButton(
            tooltip: 'Previous page',
            padding: EdgeInsets.zero,
            onPressed: (tabController.index > 0) ? () => onPageSelected(tabController.index - 1) : null,
            icon: const Icon(Icons.arrow_left_rounded, size: 32.0),
          ),
          TabPageSelector(controller: tabController, color: colorScheme.surface, selectedColor: colorScheme.primary),
          IconButton(
            tooltip: 'Next page',
            padding: EdgeInsets.zero,
            onPressed: (tabController.index < tabController.length - 1) ? () => onPageSelected(tabController.index + 1) : null,
            icon: const Icon(Icons.arrow_right_rounded, size: 32.0),
          ),
        ],
      ),
    );
  }
}
