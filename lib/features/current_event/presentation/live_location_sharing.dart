import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/api/api_client.dart';
import 'local_map_location.dart';

final liveLocationSourceProvider = Provider<LocalLocationSource>(
  (ref) => DeviceLocationSource(background: true),
);

final requestBackgroundSharingProvider = Provider<Future<bool> Function()>((
  ref,
) {
  return () async {
    if (kIsWeb) return false;
    if (defaultTargetPlatform == TargetPlatform.android) {
      if (!(await Permission.notification.request()).isGranted) return false;
    }
    return (await Permission.locationAlways.request()).isGranted;
  };
});

final liveLocationSharingProvider = Provider<LiveLocationSharing>((ref) {
  final client = ref.watch(apiClientProvider);
  ApiSession? session;
  final sharing = LiveLocationSharing(
    source: ref.watch(localLocationSourceProvider),
    backgroundSource: ref.watch(liveLocationSourceProvider),
    backgroundAllowed: () async =>
        !kIsWeb &&
        (await Permission.locationAlways.status).isGranted &&
        (defaultTargetPlatform != TargetPlatform.android ||
            (await Permission.notification.status).isGranted),
    observeLifecycle: true,
    beginSession: () => session = client.captureSession(),
    endSession: () {
      session?.cancel();
      session = null;
    },
    sessionActive: () => session?.isActive == true,
    publish: (share, position, initial) => client.put(
      '/events/${share.eventId}/location${initial ? '' : '/coordinates'}',
      session: session,
      data: {
        'dayIndex': share.dayIndex,
        'latitude': position.latitude,
        'longitude': position.longitude,
        if (initial) 'visibility': share.visibility,
        if (initial) 'expiresInMinutes': share.duration.inMinutes,
      },
    ),
    remove: (eventId) => client.deleteWithData(
      '/events/$eventId/location',
      data: const {},
      session: session,
    ),
  );
  client.sessionChanges.addListener(sharing.reset);
  ref.onDispose(() {
    client.sessionChanges.removeListener(sharing.reset);
    sharing.dispose();
  });
  return sharing;
});

class LiveShare {
  const LiveShare({
    required this.eventId,
    required this.dayIndex,
    required this.visibility,
    required this.duration,
    required this.expiresAt,
    this.background = false,
  });
  final bool background;
  final String eventId;
  final int dayIndex;
  final String visibility;
  final Duration duration;
  final DateTime expiresAt;
}

/// One explicitly enabled sharing session, independent of the map widget.
/// Updates never renew the server expiry or change the selected audience.
class LiveLocationSharing extends ChangeNotifier with WidgetsBindingObserver {
  LiveLocationSharing({
    required this.source,
    this.backgroundSource,
    this.backgroundAllowed,
    this.observeLifecycle = false,
    required this.publish,
    required this.remove,
    required this.beginSession,
    required this.endSession,
    required this.sessionActive,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now {
    if (observeLifecycle) WidgetsBinding.instance.addObserver(this);
  }
  final LocalLocationSource source;
  final LocalLocationSource? backgroundSource;
  final Future<bool> Function()? backgroundAllowed;
  final bool observeLifecycle;
  LocalLocationSource? _trackingSource;
  Future<void>? _cancelling;
  Position? lastPosition;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused &&
        (active ?? _startingShare)?.background == false) {
      _stopAutomatically('已離開 App，前景分享已停止');
    } else if (state == AppLifecycleState.resumed) {
      unawaited(tick());
    }
  }

  final Future<void> Function(LiveShare, Position, bool initial) publish;
  final Future<void> Function(String) remove;
  final VoidCallback beginSession;
  final VoidCallback endSession;
  final bool Function() sessionActive;
  final DateTime Function() now;
  LiveShare? active;
  String? message;
  StreamSubscription<Position>? _subscription;
  Timer? _timer;
  Timer? _expiryTimer;
  LiveShare? _startingShare;
  Position? _pending;
  Position? _sent;
  DateTime? _sentAt;
  Future<void>? _upload;
  int _generation = 0;
  bool _disposed = false;
  bool _stopping = false;
  bool _starting = false;
  bool _ticking = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start(LiveShare share, Position initial) async {
    if (_stopping || _starting || _upload != null) {
      throw StateError('位置操作尚未完成，請稍後再試');
    }
    _starting = true;
    _startingShare = share;
    if (active != null) {
      try {
        await stop();
      } catch (_) {
        _starting = false;
        rethrow;
      }
    }
    _trackingSource = share.background ? (backgroundSource ?? source) : source;
    final generation = ++_generation;
    bool current() =>
        generation == _generation && sessionActive() && !_disposed;
    var attempted = false;
    try {
      beginSession();
      await _cancelling;
      if (share.background &&
          backgroundAllowed != null &&
          !await backgroundAllowed!()) {
        throw StateError('尚未允許背景定位，請改用前景分享');
      }
      await ensureLocationAccess(_trackingSource!);
      if (!current()) throw StateError('登入狀態已變更，請重新開啟分享');
      if (!validFix(initial) || !now().isBefore(share.expiresAt)) {
        throw StateError('定位已過期，請重新取得位置');
      }
      attempted = true;
      final operation = publish(share, initial, true);
      _upload = operation;
      await operation;
      if (!current()) throw StateError('登入狀態已變更，請重新開啟分享');
      active = share;
      lastPosition = initial;
      _sent = initial;
      _sentAt = now();
      message = null;
      _subscription = _trackingSource!.watch().listen(
        (fix) {
          if (current() && validFix(fix)) {
            _pending = fix;
            lastPosition = fix;
            _notify();
          }
        },
        onError: (Object _) {
          if (current()) _stopAutomatically('定位中斷，已停止即時分享');
        },
        onDone: () {
          if (current()) _stopAutomatically('定位已停止，請重新開啟分享');
        },
      );
      _timer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => unawaited(tick()),
      );
      _expiryTimer = Timer(
        share.expiresAt.difference(now()),
        () => _stopAutomatically('即時位置分享已到期'),
      );
      _notify();
    } catch (_) {
      if (current()) {
        // Initial publishing may have succeeded before a stream setup failure.
        if (attempted) {
          try {
            await remove(share.eventId);
          } catch (_) {
            /* Server expiry remains the bound. */
          }
        }
        reset();
      }
      rethrow;
    } finally {
      _starting = false;
      _startingShare = null;
      if (generation == _generation) _upload = null;
    }
  }

  bool validFix(Position fix) =>
      fix.latitude.isFinite &&
      fix.longitude.isFinite &&
      fix.latitude.abs() <= 90 &&
      fix.longitude.abs() <= 180 &&
      fix.timestamp.isAfter(now().subtract(const Duration(seconds: 45))) &&
      !fix.timestamp.isAfter(now().add(const Duration(seconds: 5)));

  void _stopAutomatically(String reason) {
    unawaited(stop(reason: reason).catchError((Object _) {}));
  }

  Future<void> tick() async {
    if (_ticking) return;
    _ticking = true;
    try {
      await _tick();
    } finally {
      _ticking = false;
    }
  }

  Future<void> _tick() async {
    final share = active;
    if (share == null || _disposed || _stopping) return;
    if (!sessionActive()) {
      reset();
      return;
    }
    if (!now().isBefore(share.expiresAt)) {
      try {
        await stop(reason: '即時位置分享已到期');
      } catch (_) {}
      return;
    }
    if (_upload != null) return;
    final generation = _generation;
    try {
      if (share.background &&
          backgroundAllowed != null &&
          !await backgroundAllowed!()) {
        throw StateError('背景定位權限已關閉');
      }
      await ensureLocationAccess(_trackingSource!);
    } catch (_) {
      if (generation == _generation) {
        try {
          await stop(reason: '定位權限或服務已關閉，已停止分享');
        } catch (_) {}
      }
      return;
    }
    if (generation != _generation || !sessionActive() || _stopping) return;
    final fix = _pending;
    if (fix == null || !validFix(fix)) return;
    final elapsed = now().difference(_sentAt ?? DateTime(1970));
    final previous = _sent;
    if (elapsed < const Duration(seconds: 10)) return;
    if (previous != null &&
        elapsed < const Duration(seconds: 30) &&
        Geolocator.distanceBetween(
              previous.latitude,
              previous.longitude,
              fix.latitude,
              fix.longitude,
            ) <
            10) {
      return;
    }
    _pending = null;
    final operation = _send(share, fix, generation);
    _upload = operation;
    try {
      await operation;
    } finally {
      if (identical(_upload, operation)) _upload = null;
    }
  }

  Future<void> _send(LiveShare share, Position fix, int generation) async {
    try {
      await publish(share, fix, false);
      if (generation != _generation) return;
      _sent = fix;
      _sentAt = now();
      message = null;
      _notify();
    } catch (error) {
      if (generation != _generation) return;
      final status = error is DioException ? error.response?.statusCode : null;
      if ([401, 403, 409].contains(status)) {
        reset();
        message = '分享已失效，請重新開啟';
        _notify();
      } else {
        // Keep only the newest fix; never replay a route after reconnecting.
        _pending ??= fix;
        message = '連線中斷，正在等待位置同步';
        _notify();
      }
    }
  }

  Future<void> stop({String? reason}) async {
    if (_stopping) return;
    _stopping = true;
    final eventId = (active ?? _startingShare)?.eventId;
    ++_generation;
    active = null;
    _pending = null;
    _timer?.cancel();
    _timer = null;
    _expiryTimer?.cancel();
    _expiryTimer = null;
    final subscription = _subscription;
    _subscription = null;
    _notify();
    try {
      _cancelling = subscription?.cancel();
      await _cancelling;
      // Serialize deletion after the last upload, so a late update cannot revive sharing.
      try {
        await _upload;
      } catch (_) {
        /* Deletion is still required. */
      }
      if (eventId != null && sessionActive()) await remove(eventId);
      message = reason;
    } catch (_) {
      message = '已停止更新；網路恢復前，對方可能仍看到最後位置直到原分享到期';
      rethrow;
    } finally {
      _upload = null;
      endSession();
      _stopping = false;
      _notify();
    }
  }

  bool get busy => _starting || _stopping;
  DateTime? get lastUploadedAt => _sentAt;
  Future<void> get released => _cancelling ?? Future.value();

  void reset() {
    ++_generation;
    active = null;
    _pending = null;
    _sent = null;
    _sentAt = null;
    _timer?.cancel();
    _timer = null;
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _cancelling = _subscription?.cancel();
    unawaited(_cancelling?.catchError((Object _) {}));
    _subscription = null;
    _upload = null;
    lastPosition = null;
    endSession();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    if (observeLifecycle) WidgetsBinding.instance.removeObserver(this);
    reset();
    super.dispose();
  }
}
