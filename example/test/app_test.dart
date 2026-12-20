import 'package:example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('counts taps and starts again when full', (tester) async {
    await tester.pumpWidget(const ExampleApp(max: 2));
    expect(find.text('0 of 2'), findsOneWidget);

    await tester.tap(find.text('Add one'));
    await tester.pump();
    expect(find.text('1 of 2'), findsOneWidget);

    await tester.tap(find.text('Add one'));
    await tester.pump();
    expect(find.text('2 of 2'), findsOneWidget);

    await tester.tap(find.text('Start again'));
    await tester.pump();
    expect(find.text('0 of 2'), findsOneWidget);
  });
}
