/// A counter that stops at [max].
class Counter {
  Counter({this.max = 10}) : assert(max > 0);

  final int max;

  int get value => _value;
  int _value = 0;

  bool get isFull => _value == max;

  /// Adds one. Returns false, and changes nothing, when the counter is full.
  bool increment() {
    if (isFull) return false;
    _value++;
    return true;
  }

  void reset() => _value = 0;
}
