import 'package:coscircle/core/utils/circle_invite_link.dart';
import 'package:coscircle/core/utils/app_qr_code.dart';
import 'package:coscircle/core/services/auth_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('canonical and legacy invitation paths normalize to the join page', () {
    for (final url in [
      'https://coscircle.app/join/CC-ABCD1234',
      '/join/CC-ABCD1234',
      'coscircle:///join/CC-ABCD1234',
      'https://coscircle.app/app/#/join/CC-ABCD1234',
      '/app/#/join/CC-ABCD1234',
    ]) {
      expect(circleInvitePath(Uri.parse(url)), '/join/CC-ABCD1234');
      expect(extractAppQrCode(url, 'join'), 'CC-ABCD1234');
    }
  });
  test('reject unrelated hosts, malformed codes and login callbacks', () {
    for (final url in [
      'https://evil.example/join/CC-ABCD1234',
      'https://coscircle.app.evil.example/join/CC-ABCD1234',
      'http://coscircle.app/join/CC-ABCD1234',
      'https://coscircle.app:444/join/CC-ABCD1234',
      'https://user@coscircle.app/join/CC-ABCD1234',
      '/join/xx',
      '/join/CC-ABCD1234/extra',
      '/join/CC-ABCD1234?redirect=https://evil.example',
      '/join/a%2Fb',
      '/api/auth/line/web/callback?code=secret',
      '/app/#/profiles/ABCD',
    ]) {
      expect(circleInvitePath(Uri.parse(url)), isNull, reason: url);
    }
  });
  test('invite survives login and onboarding next encoding', () {
    final login = Uri(
      path: '/login',
      queryParameters: {'next': '/join/CC-ABCD1234'},
    );
    final next = safeReturnPath(login.queryParameters['next']);
    final onboarding = Uri(
      path: '/onboarding',
      queryParameters: {'next': next},
    );
    expect(
      safeReturnPath(onboarding.queryParameters['next']),
      '/join/CC-ABCD1234',
    );
  });
}
