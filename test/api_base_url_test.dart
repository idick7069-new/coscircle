import 'package:coscircle/core/api/api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an unconfigured client defaults to the production GCP domain', () {
    expect(ApiClient(baseUrl: '').baseUrl, 'https://coscircle.app/api');
  });
}
