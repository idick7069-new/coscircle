import 'dart:typed_data';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coscircle/core/utils/media_byte_cache.dart';
import 'package:coscircle/core/utils/secure_media_image.dart';

void main() {
  test('private bytes are bounded, LRU, and explicitly clearable', () {
    final cache = MediaByteCache(maxBytes: 8);
    MediaBytes entry(int n) => MediaBytes(Uint8List(n), 'etag');
    cache.put('a', entry(4));
    cache.put('b', entry(4));
    cache.get('a');
    cache.put('c', entry(4));
    expect(cache.get('b'), isNull);
    expect(cache.get('a'), isNotNull);
    cache.put('large', entry(9));
    expect(cache.get('large'), isNull);
    cache.clear();
    expect(cache.get('a'), isNull);
  });
  test(
    'signed URL rotation still revalidates; display size selects derivative, preview selects original',
    () async {
      const base =
          'https://coscircle.app/uploads/12345678-1234-4123-8123-123456789012.png';
      final a = SecureMediaImage('$base?e=1000&s=a');
      final b = SecureMediaImage('$base?e=1060&s=b');
      expect(a, isNot(b));
      final avatar = await a.obtainKey(
        const ImageConfiguration(size: Size(40, 40), devicePixelRatio: 3),
      );
      expect(avatar.width, 128);
      final card = await a.obtainKey(
        const ImageConfiguration(size: Size(300, 200), devicePixelRatio: 2),
      );
      expect(card.width, 768);
      expect(card, isNot(avatar));
      final original = await card.originalImage.obtainKey(
        const ImageConfiguration(size: Size(40, 40)),
      );
      expect(original.width, 0);
      expect(original.original, isTrue);
      expect(original, isNot(card));
    },
  );
}
