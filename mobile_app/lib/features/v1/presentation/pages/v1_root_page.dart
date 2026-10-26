import 'package:flutter/material.dart';

import '../../../../app/widgets/v1_root_navigation.dart';

class V1RootPage extends StatelessWidget {
  const V1RootPage({
    super.key,
    required this.current,
    required this.child,
  });

  final String current;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return V1RootNavigation(current: current, child: child);
  }
}
