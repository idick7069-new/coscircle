/// Only known CosCircle invite URLs may become an in-app destination.
String? circleInvitePath(Uri uri) {
  final appScheme = uri.scheme == 'coscircle' && uri.host.isEmpty;
  if (!appScheme &&
      uri.hasAuthority &&
      (uri.scheme != 'https' ||
          uri.host != 'coscircle.app' ||
          uri.userInfo.isNotEmpty ||
          uri.port != 443)) {
    return null;
  }
  final target =
      (uri.path == '/app/' || uri.path == '/app') &&
          uri.fragment.startsWith('/join/')
      ? Uri.tryParse(uri.fragment)
      : uri;
  if (target == null ||
      target.hasQuery ||
      (target != uri && target.hasFragment)) {
    return null;
  }
  final parts = target.pathSegments;
  if (parts.length != 2 ||
      parts.first != 'join' ||
      !RegExp(r'^[A-Za-z0-9_-]{4,80}$').hasMatch(parts.last)) {
    return null;
  }
  return '/join/${parts.last}';
}
