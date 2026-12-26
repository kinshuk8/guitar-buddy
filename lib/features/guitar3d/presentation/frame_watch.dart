/// Notices a phone that can't draw the 3D view smoothly.
///
/// One slow frame means nothing (a page opening, a render starting), so it
/// takes a sustained run of them.
final class FrameWatch {
  static const window = 60;
  static const slow = Duration(milliseconds: 40);

  final _recent = <bool>[];

  /// True once most of the last [window] frames were too slow.
  bool add(Duration frame) {
    _recent.add(frame > slow);
    if (_recent.length > window) _recent.removeAt(0);
    return _recent.length == window && _recent.where((s) => s).length > window * 0.6;
  }

  void reset() => _recent.clear();
}
