import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'media_byte_cache.dart';

Future<Uint8List> revalidatedMedia(
  Dio dio,
  Uri uri, {
  required Object cacheKey,
  required bool Function() isActive,
}) async {
  final cached = mediaByteCache.get(cacheKey);
  try {
    if (!isActive()) throw StateError('登入狀態已變更');
    final response = await dio.get<List<int>>(
      uri.toString(),
      options: Options(
        responseType: ResponseType.bytes,
        headers: {if (cached != null) 'If-None-Match': cached.etag},
        validateStatus: (status) => status == 200 || status == 304,
      ),
    );
    if (!isActive()) throw StateError('登入狀態已變更');
    if (response.statusCode == 304) {
      if (cached == null) throw StateError('圖片快取已失效');
      return cached.bytes;
    }
    final bytes = Uint8List.fromList(response.data!);
    final etag = response.headers.value('etag');
    if (etag != null) mediaByteCache.put(cacheKey, MediaBytes(bytes, etag));
    return bytes;
  } catch (_) {
    mediaByteCache.remove(cacheKey);
    rethrow;
  }
}
