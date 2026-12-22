import 'package:flutter/widgets.dart';

/// Entry points into screens that live outside the production navigation yet
/// (info, requests, documents, language and theme sheet). Pages show the matching
/// row or tile only when the callback is provided, so a build that does not
/// provide this widget keeps its current layout.
class FigmaEntries extends InheritedWidget {
  const FigmaEntries({
    super.key,
    required super.child,
    this.onRequests,
    this.onFaq,
    this.onAttractions,
    this.onMenu,
    this.onDocuments,
    this.onLanguageTheme,
  });

  final VoidCallback? onRequests;
  final VoidCallback? onFaq;
  final VoidCallback? onAttractions;
  final VoidCallback? onMenu;
  final VoidCallback? onDocuments;
  final VoidCallback? onLanguageTheme;

  static FigmaEntries? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FigmaEntries>();

  @override
  bool updateShouldNotify(FigmaEntries old) => false;
}
