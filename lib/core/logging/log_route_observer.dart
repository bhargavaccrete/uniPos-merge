import 'package:flutter/widgets.dart';

import 'breadcrumbs.dart';

/// Records which screen is open (LogEvent.screen) and each screen change as a
/// breadcrumb step. Never the route's arguments, which can hold customer data.
///
/// Most screens here are pushed as unnamed `MaterialPageRoute`s, so when a
/// route has no name the screen's widget class name is used instead
/// ("RetailCheckoutScreen"), read after the route's first frame.
class LogRouteObserver extends NavigatorObserver {
  static final _screenName = RegExp(r'(Screen|Page|View)$');

  String _name(Route<dynamic>? route) {
    if (route == null) return '';
    final name = route.settings.name;
    if (name != null && name.isNotEmpty) return name == '/' ? 'home' : name;
    if (route is PopupRoute) return 'dialog';
    return 'screen';
  }

  /// The first widget below [route] whose class name ends in Screen / Page /
  /// View, or null when there is none (or the route is not built yet).
  @visibleForTesting
  static String? screenClassOf(Route<dynamic> route) {
    if (route is! ModalRoute) return null;
    final root = route.subtreeContext;
    if (root == null) return null;
    String? found;
    var visited = 0;
    void visit(Element e) {
      if (found != null || visited++ > 400) return;
      final type = e.widget.runtimeType.toString();
      if (!type.startsWith('_') && _screenName.hasMatch(type)) {
        found = type;
        return;
      }
      e.visitChildElements(visit);
    }

    try {
      (root as Element).visitChildElements(visit);
    } catch (_) {}
    return found;
  }

  void _show(Route<dynamic>? route, String verb) {
    try {
      if (route == null) return;
      final name = _name(route);
      if (name != 'screen') {
        if (route is! PopupRoute) Breadcrumbs.currentScreen = name;
        Breadcrumbs.add('$verb $name');
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          final resolved = screenClassOf(route) ?? 'screen';
          Breadcrumbs.currentScreen = resolved;
          Breadcrumbs.add('$verb $resolved');
        } catch (_) {}
      });
    } catch (_) {}
  }

  String _nameNow(Route<dynamic> route) {
    final name = _name(route);
    return name == 'screen' ? (screenClassOf(route) ?? name) : name;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _show(route, 'open');

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    try {
      Breadcrumbs.add('close ${_nameNow(route)}');
      if (previousRoute != null && previousRoute is! PopupRoute) {
        Breadcrumbs.currentScreen = _nameNow(previousRoute);
      }
    } catch (_) {}
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _show(newRoute, 'open');
}
