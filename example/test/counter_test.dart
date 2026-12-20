import 'package:example/src/counter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('starts at zero', () {
    expect(Counter().value, 0);
  });

  test('counts up to the maximum and then stops', () {
    final counter = Counter(max: 2);

    expect(counter.increment(), isTrue);
    expect(counter.increment(), isTrue);
    expect(counter.isFull, isTrue);
    expect(counter.increment(), isFalse);
    expect(counter.value, 2);
  });

  test('reset starts again', () {
    final counter = Counter(max: 1)..increment();

    counter.reset();

    expect(counter.value, 0);
    expect(counter.isFull, isFalse);
  });
}
