import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import '../api/api_client.dart';
import 'revalidated_media.dart';

bool isProtectedMedia(String value) {
  final uri = Uri.tryParse(value);
  return uri?.scheme == 'https' &&
      uri?.host == 'coscircle.app' &&
      uri!.path.startsWith('/uploads/');
}

class SecureMediaImage extends ImageProvider<SecureMediaImage> {
  SecureMediaImage(this.url, {this.original = false})
    : sessionVersion = ApiClient.mediaClient?.sessionVersion ?? 0,
      width = original ? 0 : 768,
      owner = ApiClient.mediaClient;
  SecureMediaImage._(
    this.url,
    this.sessionVersion,
    this.original,
    this.width,
    this.owner,
  );
  final ApiClient? owner;
  final String url;
  final int sessionVersion;
  final bool original;
  final int width;

  SecureMediaImage get originalImage =>
      SecureMediaImage._(url, sessionVersion, true, 0, owner);

  @override
  Future<SecureMediaImage> obtainKey(ImageConfiguration configuration) {
    if (original) return SynchronousFuture(this);
    final size = configuration.size;
    final pixels = size == null
        ? 768.0
        : size.longestSide * (configuration.devicePixelRatio ?? 1);
    final selected = [
      128,
      384,
      768,
      1280,
    ].firstWhere((w) => w >= pixels, orElse: () => 1280);
    return SynchronousFuture(
      SecureMediaImage._(url, sessionVersion, false, selected, owner),
    );
  }

  @override
  ImageStreamCompleter loadImage(
    SecureMediaImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(codec: key._load(decode), scale: 1);
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    var uri = Uri.parse(url);
    final client = owner;
    bool active() =>
        identical(client, ApiClient.mediaClient) &&
        (client == null || client.sessionVersion == sessionVersion);
    if (!active()) {
      throw StateError('登入狀態已變更');
    }
    final cacheKey = (client, sessionVersion, uri.path, width);
    final expires = int.tryParse(uri.queryParameters['e'] ?? '') ?? 0;
    if (expires <= DateTime.now().millisecondsSinceEpoch ~/ 1000 + 30) {
      if (client == null) throw StateError('圖片連線尚未準備完成');
      final response = await client.post('/media/sign', data: {'url': url});
      if (!active()) throw StateError('登入狀態已變更');
      uri = Uri.parse((response.data as Map)['url'] as String);
    }
    uri = uri.replace(
      queryParameters: {
        for (final entry in uri.queryParameters.entries)
          if (entry.key != 'w') entry.key: entry.value,
        if (width > 0) 'w': '$width',
      },
    );
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
    try {
      final bytes = await revalidatedMedia(
        dio,
        uri,
        cacheKey: cacheKey,
        isActive: active,
      );
      return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } finally {
      dio.close();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SecureMediaImage &&
      other.url == url &&
      other.sessionVersion == sessionVersion &&
      identical(other.owner, owner) &&
      other.width == width;
  @override
  int get hashCode => Object.hash(url, sessionVersion, owner, width);
}
