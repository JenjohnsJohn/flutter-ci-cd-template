import 'package:flutter/widgets.dart';

import 'src/counter.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key, this.max = _maxCount});

  /// How far the counter goes, from the define file of the flavour
  /// (`config/dev.json`, `config/prod.json`). 10 without one.
  static const _maxCount = int.fromEnvironment('MAX_COUNT', defaultValue: 10);

  final int max;

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: const String.fromEnvironment(
        'APP_TITLE',
        defaultValue: 'CI example',
      ),
      color: const Color(0xFF1565C0),
      builder: (context, _) => CounterPage(max: max),
    );
  }
}

class CounterPage extends StatefulWidget {
  const CounterPage({super.key, required this.max});

  final int max;

  @override
  State<CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<CounterPage> {
  late final Counter _counter = Counter(max: widget.max);

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${_counter.value} of ${_counter.max}',
              style: const TextStyle(color: Color(0xFF000000), fontSize: 32),
            ),
            const SizedBox(height: 24),
            _Button(
              label: _counter.isFull ? 'Start again' : 'Add one',
              onTap: () => setState(() {
                if (!_counter.increment()) _counter.reset();
              }),
            ),
          ],
        ),
      ),
    );
  }
}

class _Button extends StatelessWidget {
  const _Button({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF1565C0),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 16),
            ),
          ),
        ),
      ),
    );
  }
}
