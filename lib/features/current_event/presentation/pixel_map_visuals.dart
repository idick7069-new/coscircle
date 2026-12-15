import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/providers/theme_mode_provider.dart';

/// Presentation only: these colors and bitmaps never contain coordinates or ACLs.
class PixelMapPalette {
  const PixelMapPalette(
    this.land,
    this.building,
    this.road,
    this.park,
    this.text,
    this.panel,
    this.primary,
    this.peer,
    this.meeting,
  );
  final Color land, building, road, park, text, panel, primary, peer, meeting;

  static PixelMapPalette forMode(CosCircleThemeMode mode) => switch (mode) {
    CosCircleThemeMode.neonDark => const PixelMapPalette(
      Color(0xff10192a),
      Color(0xff1a2940),
      Color(0xff40516b),
      Color(0xff163b3b),
      Color(0xffb9c5dc),
      Color(0xff151d32),
      Color(0xff6de3ce),
      Color(0xffb3a5ff),
      Color(0xfff49bb5),
    ),
    CosCircleThemeMode.morandiLight => const PixelMapPalette(
      Color(0xff25324a),
      Color(0xff2c3d57),
      Color(0xff61738e),
      Color(0xff244951),
      Color(0xffd7eeff),
      Color(0xff1d2943),
      Color(0xffa8d8ff),
      Color(0xffb3a5ff),
      Color(0xfff4b5b5),
    ),
    CosCircleThemeMode.whitePixel => const PixelMapPalette(
      Color(0xfff5f6f2),
      Color(0xffe6eae7),
      Color(0xffd1d8df),
      Color(0xffddebe0),
      Color(0xff4f5c72),
      Color(0xfffafbfe),
      Color(0xff176b5c),
      Color(0xff6750a4),
      Color(0xffb83d62),
    ),
  };

  String get style {
    String hex(Color color) =>
        '#${color.toARGB32().toRadixString(16).substring(2)}';
    Map<String, Object> color(String feature, String element, Color value) => {
      'featureType': feature,
      'elementType': element,
      'stylers': [
        {'color': hex(value)},
      ],
    };
    return jsonEncode([
      color('all', 'geometry', land),
      color('all', 'labels.text.fill', text),
      {
        'elementType': 'labels.text.stroke',
        'stylers': [
          {'visibility': 'off'},
        ],
      },
      {
        'featureType': 'landscape',
        'elementType': 'labels',
        'stylers': [
          {'visibility': 'off'},
        ],
      },
      {
        'featureType': 'road.local',
        'elementType': 'labels',
        'stylers': [
          {'visibility': 'off'},
        ],
      },
      {
        'featureType': 'transit',
        'elementType': 'labels',
        'stylers': [
          {'visibility': 'off'},
        ],
      },
      {
        'featureType': 'poi',
        'elementType': 'labels',
        'stylers': [
          {'visibility': 'off'},
        ],
      },
      {
        'featureType': 'road',
        'elementType': 'labels.icon',
        'stylers': [
          {'visibility': 'off'},
        ],
      },
      color('landscape.man_made', 'geometry', building),
      color('road', 'geometry', road),
      color('road', 'geometry.stroke', land),
      color('poi.park', 'geometry', park),
      color('water', 'geometry', park),
      color('transit', 'geometry', building),
      // Keep transit names so attendees can still identify stations and exits.
      {
        'featureType': 'transit.station',
        'elementType': 'labels',
        'stylers': [
          {'visibility': 'on'},
        ],
      },
      {
        'featureType': 'transit.station.bus',
        'elementType': 'labels',
        'stylers': [
          {'visibility': 'off'},
        ],
      },
    ]);
  }
}

final pixelMapIconsProvider =
    FutureProvider.family<PixelMapIcons, CosCircleThemeMode>(
      (ref, mode) => PixelMapIcons.create(PixelMapPalette.forMode(mode)),
    );

class PixelMapIcons {
  const PixelMapIcons(this.self, this.peer, this.meeting, this.draft);
  final BitmapDescriptor self, peer, meeting, draft;
  static Future<PixelMapIcons> create(PixelMapPalette palette) async =>
      PixelMapIcons(
        await pixelPersonMarker(palette, isSelf: true),
        await pixelPersonMarker(palette),
        await pixelMeetingMarker(palette),
        await pixelMeetingMarker(palette, draft: true),
      );
}

Path _pixelFrame() => Path()
  ..moveTo(8, 0)
  ..lineTo(48, 0)
  ..lineTo(48, 4)
  ..lineTo(52, 4)
  ..lineTo(52, 8)
  ..lineTo(56, 8)
  ..lineTo(56, 60)
  ..lineTo(52, 60)
  ..lineTo(52, 64)
  ..lineTo(36, 64)
  ..lineTo(36, 68)
  ..lineTo(32, 68)
  ..lineTo(32, 72)
  ..lineTo(24, 72)
  ..lineTo(24, 68)
  ..lineTo(20, 68)
  ..lineTo(20, 64)
  ..lineTo(4, 64)
  ..lineTo(4, 60)
  ..lineTo(0, 60)
  ..lineTo(0, 8)
  ..lineTo(4, 8)
  ..lineTo(4, 4)
  ..lineTo(8, 4)
  ..close();

Future<BitmapDescriptor> _bitmap(
  void Function(Canvas) draw, {
  Size size = const Size(56, 80),
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(2);
  draw(canvas);
  final picture = recorder.endRecording();
  ui.Image? image;
  try {
    image = await picture.toImage(
      (size.width * 2).round(),
      (size.height * 2).round(),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('無法建立地圖標記');
    return BitmapDescriptor.bytes(
      bytes.buffer.asUint8List(),
      width: size.width,
      height: size.height,
    );
  } finally {
    image?.dispose();
    picture.dispose();
  }
}

Future<BitmapDescriptor> pixelPersonMarker(
  PixelMapPalette palette, {
  ui.Image? avatar,
  bool isSelf = false,
  bool circleMember = false,
  String nickname = '',
  String characterName = '',
  String roleMark = '',
}) => _bitmap((canvas) {
  if (characterName.isNotEmpty) {
    final bubble = Paint()..color = palette.panel;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(6, 0, 100, 22),
        const Radius.circular(7),
      ),
      bubble,
    );
    canvas.drawPath(
      Path()
        ..moveTo(52, 21)
        ..lineTo(60, 21)
        ..lineTo(56, 26)
        ..close(),
      bubble,
    );
    final name = TextPainter(
      text: TextSpan(
        text: characterName,
        style: TextStyle(
          color: palette.text,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 90);
    name.paint(canvas, Offset((112 - name.width) / 2, (22 - name.height) / 2));
    name.dispose();
    canvas.translate(28, 26);
  }
  final accent = isSelf ? palette.primary : palette.peer;
  final paint = Paint()
    ..isAntiAlias = false
    ..color = accent;
  canvas.drawPath(_pixelFrame(), paint);
  paint.color = palette.panel;
  canvas.drawRect(const Rect.fromLTWH(4, 8, 48, 48), paint);
  canvas.drawRect(const Rect.fromLTWH(8, 4, 40, 56), paint);
  const destination = Rect.fromLTWH(8, 8, 40, 40);
  if (avatar != null) {
    // Crop, never stretch. Keep the person's real avatar recognizable.
    final side = avatar.width < avatar.height ? avatar.width : avatar.height;
    final source = Rect.fromLTWH(
      (avatar.width - side) / 2,
      (avatar.height - side) / 2,
      side.toDouble(),
      side.toDouble(),
    );
    canvas.drawImageRect(
      avatar,
      source,
      destination,
      Paint()
        ..isAntiAlias = false
        ..filterQuality = FilterQuality.none,
    );
  } else if (roleMark.isNotEmpty) {
    final role = TextPainter(
      text: TextSpan(
        text: roleMark,
        style: TextStyle(
          color: accent,
          fontSize: 26,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: destination.width);
    role.paint(
      canvas,
      Offset(
        destination.center.dx - role.width / 2,
        destination.center.dy - role.height / 2,
      ),
    );
    role.dispose();
  } else {
    // Neutral bust placeholder, no invented identity or full-body character.
    paint.color = accent;
    canvas.drawRect(const Rect.fromLTWH(20, 12, 16, 4), paint);
    canvas.drawRect(const Rect.fromLTWH(16, 16, 24, 12), paint);
    canvas.drawRect(const Rect.fromLTWH(20, 28, 16, 4), paint);
    canvas.drawRect(const Rect.fromLTWH(24, 32, 8, 4), paint);
    canvas.drawRect(const Rect.fromLTWH(16, 36, 24, 8), paint);
  }
  _caption(
    canvas,
    nickname.isEmpty ? (isSelf ? '你' : '同好') : nickname,
    palette.text,
  );
  if (isSelf || circleMember) {
    paint.color = palette.panel;
    canvas.drawRect(const Rect.fromLTWH(42, 34, 14, 14), paint);
    paint.color = isSelf ? palette.primary : palette.peer;
    canvas.drawRect(const Rect.fromLTWH(45, 37, 8, 8), paint);
  }
}, size: characterName.isEmpty ? const Size(56, 80) : const Size(112, 106));

Future<BitmapDescriptor> pixelMeetingMarker(
  PixelMapPalette palette, {
  bool draft = false,
}) => _bitmap((canvas) {
  final paint = Paint()
    ..isAntiAlias = false
    ..color = draft ? palette.primary : palette.meeting;
  canvas.drawPath(_pixelFrame(), paint);
  paint.color = palette.panel;
  canvas.drawRect(const Rect.fromLTWH(4, 8, 48, 48), paint);
  canvas.drawRect(const Rect.fromLTWH(8, 4, 40, 56), paint);
  paint.color = draft ? palette.primary : palette.meeting;
  canvas.drawRect(const Rect.fromLTWH(16, 12, 4, 32), paint);
  canvas.drawRect(const Rect.fromLTWH(20, 12, 20, 12), paint);
  canvas.drawRect(const Rect.fromLTWH(20, 24, 12, 4), paint);
  _caption(canvas, draft ? '草稿' : '集合', palette.text);
  if (draft) {
    canvas.drawRect(const Rect.fromLTWH(36, 32, 4, 12), paint);
    canvas.drawRect(const Rect.fromLTWH(32, 36, 12, 4), paint);
  }
});

void _caption(Canvas canvas, String label, Color color) {
  final text = TextPainter(
    text: TextSpan(
      text: label,
      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: 38);
  // Keep fallback fonts and emoji inside the footer, clear of the pixel border.
  final scale = text.height > 9 ? 9 / text.height : 1.0;
  canvas.save();
  canvas.translate(
    (56 - text.width * scale) / 2,
    50 + (9 - text.height * scale) / 2,
  );
  canvas.scale(scale);
  text.paint(canvas, Offset.zero);
  canvas.restore();
  text.dispose();
}

/// Resolve through the normal ImageProvider path, including protected-media ACLs.
/// Cloning keeps ownership separate from Flutter's shared image cache.
Future<ui.Image?> resolveMarkerAvatar(ImageProvider? provider) async {
  if (provider == null) return null;
  final stream = ResizeImage(
    provider,
    width: 64,
    height: 64,
    policy: ResizeImagePolicy.fit,
  ).resolve(const ImageConfiguration(size: Size(64, 64), devicePixelRatio: 1));
  final ready = Completer<ui.Image>();
  late ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!ready.isCompleted) ready.complete(info.image.clone());
    },
    onError: (Object error, StackTrace? stack) {
      if (!ready.isCompleted) ready.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  try {
    return await ready.future.timeout(const Duration(seconds: 8));
  } catch (_) {
    return null;
  } finally {
    stream.removeListener(listener);
  }
}
