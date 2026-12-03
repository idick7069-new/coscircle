import 'package:coscircle/core/utils/public_app_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'profile sharing defaults to the production domain without build defines',
    () {
      expect(
        publicAppLink('/profiles/public-code'),
        'https://coscircle.app/app/#/profiles/public-code',
      );
    },
  );
}
