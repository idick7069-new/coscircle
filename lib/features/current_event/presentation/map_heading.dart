import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

final mapHeadingFactoryProvider = Provider<MapHeading Function()>(
  (ref) =>
      () => MapHeading(),
);

class MapHeading extends ChangeNotifier {
  MapHeading({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  int _generation = 0;
  StreamSubscription<dynamic>? _subscription;
  Timer? _expiry;
  double? _compass, _course;
  DateTime? _compassAt, _courseAt;
  String _reference = '手機朝向';
  String? _compassIssue;
  double? _compassAccuracy;
  String? _compassProvider;
  List<Map<dynamic, dynamic>> _sourceQuality = const [];
  String? get compassProvider => _compassProvider;
  List<Map<dynamic, dynamic>> get sourceQuality => _sourceQuality;
  double? get compassAccuracy => _compassAccuracy;
  String? get unavailableReason => _compassIssue;
  bool _fresh(DateTime? at, int seconds) {
    if (at == null) return false;
    final age = _now().difference(at);
    return age >= Duration.zero && age < Duration(seconds: seconds);
  }

  double? get degrees {
    if (_fresh(_compassAt, 5)) return _compass;
    if (_fresh(_courseAt, 6)) return _course;
    return null;
  }

  bool get approximate => _fresh(_compassAt, 5) && (_compassAccuracy ?? 0) > 25;
  double get fanHalfAngle => _fresh(_compassAt, 5)
      ? (_compassAccuracy ?? 28).clamp(28, 45).toDouble()
      : 28;

  String get label {
    final value = degrees;
    if (value == null) {
      return switch (_compassIssue) {
        'initializing' => '指南針啟動中',
        'calibrating' => '指南針校正中',
        'interference' || 'conflicting_sources' => '指南針訊號不穩',
        'unsupported' => '裝置沒有可用指南針',
        'older_native' => '請更新 App 以使用指南針',
        _ => '方向暫不可用',
      };
    }
    const points = ['北', '東北', '東', '東南', '南', '西南', '西', '西北'];
    final cardinal = points[((value + 22.5) / 45).floor() % 8];
    final source = _fresh(_compassAt, 5) ? _reference : '移動方向';
    final description = approximate
        ? source.replaceFirst('手機朝向', '手機大致朝向')
        : source;
    return '$description · $cardinal';
  }

  void start() {
    if (_expiry != null) return;
    _expiry = Timer.periodic(
      const Duration(seconds: 1),
      (_) => notifyListeners(),
    );
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      unawaited(_startNative(_generation));
    }
  }

  Future<void> _startNative(int generation) async {
    try {
      final available = await const MethodChannel(
        'coscircle/heading-capability',
      ).invokeMethod<bool>('available');
      if (generation != _generation || _expiry == null) return;
      if (available != true) {
        _nativeIssue(generation, 'unsupported');
        return;
      }
      _subscription = const EventChannel('coscircle/heading')
          .receiveBroadcastStream()
          .listen(
            (value) {
              if (generation == _generation &&
                  _expiry != null &&
                  value is Map) {
                acceptCompass(value);
              }
            },
            onError: (Object _) {
              _nativeIssue(generation, 'unavailable');
            },
          );
    } on MissingPluginException {
      _nativeIssue(generation, 'older_native');
    } on PlatformException {
      _nativeIssue(generation, 'unavailable');
    }
  }

  void _nativeIssue(int generation, String issue) {
    if (generation != _generation || _expiry == null) return;
    _compass = null;
    _compassAt = null;
    _compassIssue = issue;
    notifyListeners();
  }

  void acceptCompass(Map<dynamic, dynamic> value) {
    final d = value['degrees'], a = value['accuracy'];
    _compassProvider = value['provider'] is String
        ? value['provider'] as String
        : null;
    final quality = value['quality'];
    _sourceQuality = quality is List
        ? List.unmodifiable(quality.whereType<Map>().take(3))
        : const [];
    final age = value['ageMillis'];
    final validAge = age == null || (age is int && age >= 0 && age <= 2000);
    _compassAccuracy = a is num && a.isFinite && a >= 0 ? a.toDouble() : null;
    final knownAccuracy = a is num && a.isFinite && a >= 0 && a <= 45;
    final highConfidenceWithoutEstimate =
        a == null &&
        value['source'] == 'magnetic' &&
        value['confidence'] == 'high';
    if (value['reliable'] == true &&
        validAge &&
        d is num &&
        d.isFinite &&
        d >= 0 &&
        d < 360 &&
        (knownAccuracy || highConfidenceWithoutEstimate)) {
      _compassIssue = null;
      _compass = d.toDouble();
      _compassAt = _now().subtract(
        Duration(milliseconds: age is int ? age : 0),
      );
      _reference = value['source'] == 'magnetic' ? '手機朝向（磁北）' : '手機朝向';
    } else {
      _compass = null;
      _compassAt = null;
      _compassIssue = value['reason'] is String
          ? value['reason'] as String
          : null;
    }
    notifyListeners();
  }

  void acceptPosition(Position? p) {
    // Zero heading accuracy on Web means unknown, not perfect north accuracy.
    final age = p == null
        ? const Duration(days: 1)
        : _now().difference(p.timestamp);
    if (p != null &&
        age >= Duration.zero &&
        age < const Duration(seconds: 6) &&
        p.accuracy.isFinite &&
        p.accuracy <= 25 &&
        p.speed.isFinite &&
        p.speed >= 0.8 &&
        p.speedAccuracy.isFinite &&
        p.speedAccuracy >= 0 &&
        p.speed - p.speedAccuracy >= 0.5 &&
        p.heading.isFinite &&
        p.heading >= 0 &&
        p.heading < 360 &&
        p.headingAccuracy > 0 &&
        p.headingAccuracy <= 25) {
      _course = p.heading;
      _courseAt = p.timestamp;
    } else {
      _course = null;
      _courseAt = null;
    }
    notifyListeners();
  }

  void stop() {
    _generation++;
    _expiry?.cancel();
    _expiry = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _compass = null;
    _compassAt = null;
    _course = null;
    _courseAt = null;
    _compassIssue = null;
    _compassAccuracy = null;
    _compassProvider = null;
    _sourceQuality = const [];
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

double headingFanRadius(LatLng origin, double zoom) =>
    (96 *
            156543.03392 *
            math.cos(origin.latitude * math.pi / 180).abs() /
            math.pow(2, zoom.clamp(0, 22)))
        .clamp(6, 2000)
        .toDouble();

List<LatLng> directionFan(
  LatLng origin,
  double heading, {
  double zoom = 17,
  double halfAngle = 28,
}) {
  final spread = halfAngle.isFinite ? halfAngle.clamp(28, 45).toDouble() : 28.0;
  final radius = headingFanRadius(origin, zoom);
  LatLng project(double bearing, double distance) {
    final rad = bearing * math.pi / 180, lat = origin.latitude * math.pi / 180;
    return LatLng(
      origin.latitude + distance * math.cos(rad) / 111320,
      origin.longitude +
          distance *
              math.sin(rad) /
              (111320 * math.cos(lat).abs().clamp(0.01, 1)),
    );
  }

  // Closely spaced points form a smooth circular arc at map scale.
  const segments = 32;
  return [
    origin,
    for (var i = 0; i <= segments; i++)
      project(heading - spread + 2 * spread * i / segments, radius),
  ];
}
