import 'package:web/web.dart' as web;

String currentLocationRoute() {
  const attribute = 'data-madabank-initial-route';
  final capturedRoute = web.document.documentElement?.getAttribute(attribute);
  if (capturedRoute != null) {
    web.document.documentElement?.removeAttribute(attribute);
    return capturedRoute;
  }

  final hash = web.window.location.hash;
  if (hash.startsWith('#/')) return hash.substring(1);
  return '${web.window.location.pathname}${web.window.location.search}';
}
