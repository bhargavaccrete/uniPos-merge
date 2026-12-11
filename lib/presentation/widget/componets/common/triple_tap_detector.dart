import 'package:flutter/widgets.dart';

// Calls [onTripleTap] after 3 quick taps, each within [gap] of the last.
// Nothing on screen changes: a hidden support action (e.g. on a title).
class TripleTapDetector extends StatefulWidget {
  const TripleTapDetector({
    super.key,
    required this.onTripleTap,
    required this.child,
    this.gap = const Duration(milliseconds: 600),
  });

  final VoidCallback onTripleTap;
  final Widget child;
  final Duration gap;

  @override
  State<TripleTapDetector> createState() => _TripleTapDetectorState();
}

class _TripleTapDetectorState extends State<TripleTapDetector> {
  int _count = 0;
  DateTime? _last;

  void _tap() {
    final now = DateTime.now();
    final last = _last;
    _count = last != null && now.difference(last) <= widget.gap
        ? _count + 1
        : 1;
    _last = now;
    if (_count >= 3) {
      _count = 0;
      _last = null;
      widget.onTripleTap();
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: _tap,
    child: widget.child,
  );
}
