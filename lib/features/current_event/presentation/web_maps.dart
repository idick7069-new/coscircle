import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'web_maps_stub.dart' if (dart.library.js_interop) 'web_maps_web.dart';

final webMapsSdkProvider = FutureProvider.autoDispose<bool>(
  (ref) => loadWebMaps(),
);
