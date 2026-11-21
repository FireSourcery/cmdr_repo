import 'dart:math';

import 'package:flutter/material.dart';

///
/// [FloatingPanel] - a popup floating over the app, moved by dragging its header, resized from its corner.
///
/// Shown in the root overlay — above menus and bottom sheets — while [controller] is showing, yet
/// built in the context of [child], the panel's anchor in the tree: it inherits that context, and
/// lives no longer than it.
///
/// Collapsing to the header keeps the state [builder] built; closing disposes it.
///
class const FloatingPanel({
  required final OverlayPortalController controller,
  required final String title,
  required final WidgetBuilder builder,
  required final Widget child,
  final Size initialSize = const Size(1000, 560),
  final Size minSize = const Size(520, 320),
  final Alignment initialAlignment = Alignment.center,
  final List<Widget> actions = const [],
  final VoidCallback? onClose,
  super.key,
}) extends StatefulWidget {
  @override
  State<FloatingPanel> createState() => _FloatingPanelState();
}

class _FloatingPanelState() extends State<FloatingPanel> {
  static const double _headerHeight = 44;
  static const double _margin = 24; // initial placement inset

  Offset? _offset; // null until moved: placed by [FloatingPanel.initialAlignment]
  late Size _size = widget.initialSize;
  bool _isCollapsed = false;

  Size _sizeWithin(Size bounds) => Size(min(_size.width, bounds.width), min(_size.height, bounds.height));
  Size _extentWithin(Size bounds) => _isCollapsed ? Size(_sizeWithin(bounds).width, _headerHeight) : _sizeWithin(bounds);

  // the whole panel on screen, the header at least
  Offset _clamp(Offset offset, Size bounds) {
    final extent = _extentWithin(bounds);
    return Offset(offset.dx.clamp(0.0, max(0.0, bounds.width - extent.width)), offset.dy.clamp(0.0, max(0.0, bounds.height - extent.height)));
  }

  Offset _offsetWithin(Size bounds) => _clamp(_offset ?? widget.initialAlignment.inscribe(_extentWithin(bounds), (Offset.zero & bounds).deflate(_margin)).topLeft, bounds);

  void _move(Offset delta, Size bounds) => setState(() => _offset = _clamp(_offsetWithin(bounds) + delta, bounds));

  void _resize(Offset delta, Size bounds) {
    final offset = _offsetWithin(bounds);
    setState(() {
      _size = Size(
        (_size.width + delta.dx).clamp(widget.minSize.width, max(widget.minSize.width, bounds.width - offset.dx)),
        (_size.height + delta.dy).clamp(widget.minSize.height, max(widget.minSize.height, bounds.height - offset.dy)),
      );
    });
  }

  void _close() {
    widget.controller.hide();
    widget.onClose?.call();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(controller: widget.controller, overlayLocation: OverlayChildLocation.rootOverlay, overlayChildBuilder: _buildOverlay, child: widget.child);
  }

  // Stack hit-tests only its children: the rest of the overlay passes through to the app
  Widget _buildOverlay(BuildContext context) {
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bounds = constraints.biggest;
          final offset = _offsetWithin(bounds);
          final size = _sizeWithin(bounds);
          return Stack(
            children: [
              Positioned(left: offset.dx, top: offset.dy, width: size.width, child: _buildPanel(context, bounds, size)),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPanel(BuildContext context, Size bounds, Size size) {
    final theme = Theme.of(context);

    return Material(
      type: MaterialType.card,
      elevation: 16,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .94),
      shape: theme.cardTheme.shape ?? const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // pan only: a double-tap recognizer would hold every tap on the header's buttons for its timeout
          GestureDetector(
            onPanUpdate: (details) => _move(details.delta, bounds),
            child: MouseRegion(
              cursor: SystemMouseCursors.move,
              child: SizedBox(
                height: _headerHeight,
                child: Row(
                  children: [
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 10), child: Icon(Icons.drag_indicator, size: 20)),
                    Expanded(child: Text(widget.title, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis)),
                    ...widget.actions,
                    IconButton(
                      onPressed: () => setState(() => _isCollapsed = !_isCollapsed),
                      icon: Icon(_isCollapsed ? Icons.expand_more : Icons.expand_less),
                      tooltip: _isCollapsed ? 'Expand' : 'Collapse',
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(onPressed: _close, icon: const Icon(Icons.close), tooltip: 'Close', visualDensity: VisualDensity.compact),
                  ],
                ),
              ),
            ),
          ),
          // offstage while collapsed: laid out at its size, so its state and layout hold
          Visibility(
            visible: !_isCollapsed,
            maintainState: true,
            child: SizedBox(
              height: max(0.0, size.height - _headerHeight),
              child: Stack(
                children: [
                  Positioned.fill(child: widget.builder(context)),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: GestureDetector(
                      onPanUpdate: (details) => _resize(details.delta, bounds),
                      child: const MouseRegion(
                        cursor: SystemMouseCursors.resizeDownRight,
                        child: Padding(padding: EdgeInsets.all(4), child: Icon(Icons.south_east, size: 14)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
