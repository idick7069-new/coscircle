import '../models/shared_location.dart';

class LocationSyncCache {
  final _scopes = <String, _LocationFrame>{};
  int? _sessionVersion;

  Future<List<SharedLocation>> read({
    required String scope,
    required int sessionVersion,
    required Future<Map<String, dynamic>> Function(String? cursor) fetch,
  }) {
    if (_sessionVersion != sessionVersion) {
      _scopes.clear();
      _sessionVersion = sessionVersion;
    }
    final frame = _scopes.putIfAbsent(scope, _LocationFrame.new);
    if (_scopes.length > 12) _scopes.remove(_scopes.keys.first);
    // Serialize polls for a scope so a delayed response cannot overwrite a newer map.
    final task = frame.pending.then((_) async {
      final response = await fetch(frame.cursor);
      if (_sessionVersion != sessionVersion) throw StateError('登入狀態已變更');
      final reset = response['reset'] == true;
      if (!reset && frame.epoch != response['epoch']) {
        frame.cursor = null;
        throw StateError('位置同步已重設，請重新整理');
      }
      final next = reset
          ? <String, Map<String, dynamic>>{}
          : Map.of(frame.rows);
      for (final id in response['removed'] as List) {
        next.remove('$id');
      }
      for (final item in response['updates'] as List) {
        final patch = Map<String, dynamic>.from(item as Map);
        final id = '${patch['userId']}';
        next[id] = {...?next[id], ...patch};
      }
      final locations = next.values.map(SharedLocation.fromJson).toList();
      frame.rows = next;
      frame.cursor = response['cursor'] as String;
      frame.epoch = response['epoch'] as String;
      return locations;
    });
    frame.pending = task.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return task;
  }
}

class _LocationFrame {
  String? cursor;
  String? epoch;
  Map<String, Map<String, dynamic>> rows = {};
  Future<void> pending = Future.value();
}
