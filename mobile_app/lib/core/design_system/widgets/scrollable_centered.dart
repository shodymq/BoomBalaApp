import 'package:flutter/widgets.dart';

/// Centres [child] when it fits and lets it scroll when it does not (large
/// text, small screens), so full-screen state cards never overflow.
class ScrollableCentered extends StatelessWidget {
  const ScrollableCentered({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(child: child),
        ),
      ),
    );
  }
}
