import 'package:flutter/material.dart';

import 'layout.dart';
import 'sizes.dart';

/// Panes side by side, sized by ratio, with draggable dividers.
///
/// Dragging moves the boundary between two neighbours only; the other panes
/// keep their width. Double-tapping a divider restores [defaultRatios].
class ResizablePanes extends StatefulWidget {
  const ResizablePanes({
    super.key,
    required this.ratios,
    required this.defaultRatios,
    required this.children,
    required this.onChanged,
  });

  final List<double> ratios;
  final List<double> defaultRatios;
  final List<Widget> children;

  /// Called once a drag ends, with ratios that sum to 1.
  final ValueChanged<List<double>> onChanged;

  @override
  State<ResizablePanes> createState() => _ResizablePanesState();
}

class _ResizablePanesState extends State<ResizablePanes> {
  List<double>? _dragging;

  List<double> get _ratios => _dragging ?? widget.ratios;

  List<double> _normalized(List<double> r) {
    final sum = r.fold<double>(0, (a, b) => a + b);
    return [for (final v in r) v / sum];
  }

  void _drag(int i, double dx, List<double> widths, LayoutSpec spec) {
    final next = [...widths];
    final pair = next[i] + next[i + 1];
    final min = spec.minPaneWidth * context.sizes.scale;
    next[i] = (next[i] + dx).clamp(min, pair - min);
    next[i + 1] = pair - next[i];
    setState(() => _dragging = _normalized(next));
  }

  void _end() {
    final r = _dragging;
    _dragging = null;
    if (r != null) widget.onChanged(r);
  }

  @override
  Widget build(BuildContext context) {
    final spec = LayoutScope.of(context).spec;
    final z = context.sizes;
    assert(widget.children.length == widget.ratios.length);
    return LayoutBuilder(
      builder: (context, constraints) {
        final widths = spec.paneWidths(
          constraints.maxWidth,
          _ratios,
          divider: z.divider,
          scale: z.scale,
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < widget.children.length; i++) ...[
              SizedBox(width: widths[i], child: widget.children[i]),
              if (i < widget.children.length - 1)
                _Divider(
                  width: z.divider,
                  onDrag: (dx) => _drag(i, dx, widths, spec),
                  onEnd: _end,
                  onReset: () => widget.onChanged(widget.defaultRatios),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _Divider extends StatefulWidget {
  const _Divider({
    required this.width,
    required this.onDrag,
    required this.onEnd,
    required this.onReset,
  });

  final double width;
  final ValueChanged<double> onDrag;
  final VoidCallback onEnd;
  final VoidCallback onReset;

  @override
  State<_Divider> createState() => _DividerState();
}

class _DividerState extends State<_Divider> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Semantics(
        label: 'Kéo để đổi độ rộng cột',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) => widget.onEnd(),
          onDoubleTap: widget.onReset,
          child: SizedBox(
            width: widget.width,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: _hover ? context.sizes.space(0.75) : 1,
                color: _hover ? color.primary : color.outlineVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
