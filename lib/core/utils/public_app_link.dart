String publicAppLink(String path) {
  const defaultUrl = 'https://coscircle.app/app';
  const configured = String.fromEnvironment(
    'PUBLIC_APP_URL',
    defaultValue: defaultUrl,
  );
  final base = (configured.isEmpty ? defaultUrl : configured).replaceAll(
    RegExp(r'/+$'),
    '',
  );
  return '$base/#$path';
}
