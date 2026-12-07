import 'dart:typed_data';

class MediaBytes {
  const MediaBytes(this.bytes, this.etag);
  final Uint8List bytes;
  final String etag;
}

/// Memory only. Bytes may be reused only after a successful server revalidation.
class MediaByteCache {
  MediaByteCache({this.maxBytes = 16 * 1024 * 1024});
  final int maxBytes;
  final _entries = <Object, MediaBytes>{};
  int _size = 0;

  MediaBytes? get(Object key) {
    final entry = _entries.remove(key);
    if (entry != null) _entries[key] = entry;
    return entry;
  }

  void remove(Object key) {
    final old = _entries.remove(key);
    if (old != null) _size -= old.bytes.length;
  }

  void put(Object key, MediaBytes value) {
    remove(key);
    if (value.bytes.length > maxBytes) return;
    while (_size + value.bytes.length > maxBytes && _entries.isNotEmpty) {
      remove(_entries.keys.first);
    }
    _entries[key] = value;
    _size += value.bytes.length;
  }

  void clear() {
    _entries.clear();
    _size = 0;
  }
}

final mediaByteCache = MediaByteCache();
