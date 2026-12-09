import 'dart:js_interop';

@JS('coscircleLoadMaps')
external JSPromise<JSBoolean> _load();

Future<bool> loadWebMaps() async {
  try {
    return (await _load().toDart).toDart;
  } catch (_) {
    return false;
  }
}
