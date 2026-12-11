import 'initial_reset_uri_stub.dart'
    if (dart.library.js_interop) 'initial_reset_uri_web.dart'
    as platform;

Uri? initialPasswordResetUri() {
  return passwordResetUriFromRoute(platform.currentLocationRoute());
}

Uri? passwordResetUriFromRoute(String route) {
  final uri = Uri.tryParse(route);
  if (uri == null) return null;
  if (uri.scheme == 'madabank' && uri.host == 'password-reset') {
    return Uri(
      path: '/password-reset',
      queryParameters: uri.queryParameters,
    );
  }
  if (uri.path == '/password-reset') return uri;
  if (uri.fragment.startsWith('/')) {
    final fragmentUri = Uri.tryParse(uri.fragment);
    if (fragmentUri?.path == '/password-reset') return fragmentUri;
  }
  return null;
}
