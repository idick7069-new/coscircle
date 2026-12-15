import 'dart:convert';
import 'dart:typed_data';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'dart:ui' as ui;
import 'package:flutter/painting.dart';
import 'package:coscircle/core/providers/theme_mode_provider.dart';
import 'package:coscircle/features/current_event/presentation/pixel_map_visuals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('three themes provide distinct valid simplified map styles', () {
    final styles = CosCircleThemeMode.values
        .map((mode) => PixelMapPalette.forMode(mode).style)
        .toList();
    expect(styles.toSet().length, 3);
    for (final style in styles) {
      final rules = jsonDecode(style) as List;
      expect(
        rules.any(
          (rule) =>
              rule['featureType'] == 'poi' &&
              rule['stylers'].single['visibility'] == 'off',
        ),
        isTrue,
      );
      expect(
        rules.any(
          (rule) =>
              rule['featureType'] == 'transit.station' &&
              rule['stylers'].single['visibility'] == 'on',
        ),
        isTrue,
      );
    }
  });

  testWidgets(
    'portrait outfit decode preserves aspect ratio before marker cropping',
    (tester) async {
      await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawRect(
          const ui.Rect.fromLTWH(0, 0, 48, 96),
          ui.Paint()..color = const ui.Color(0xFF88AAFF),
        );
        final picture = recorder.endRecording();
        final original = await picture.toImage(48, 96);
        final png = await original.toByteData(format: ui.ImageByteFormat.png);
        final resized = await resolveMarkerAvatar(
          MemoryImage(png!.buffer.asUint8List()),
        );
        try {
          expect(resized, isNotNull);
          expect(resized!.height / resized.width, closeTo(2, 0.01));
          expect(resized.height, lessThanOrEqualTo(64));
        } finally {
          resized?.dispose();
          original.dispose();
          picture.dispose();
        }
      });
    },
  );

  testWidgets('character bubble renders long names in every theme', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final mode in CosCircleThemeMode.values) {
        final palette = PixelMapPalette.forMode(mode);
        final normal = await pixelPersonMarker(palette, nickname: '同好');
        final character = await pixelPersonMarker(
          palette,
          nickname: '同好',
          characterName: '初音ミク・非常長的角色名稱也只顯示一行',
        );
        expect(
          jsonEncode(normal.toJson()),
          isNot(jsonEncode(character.toJson())),
        );
      }
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('nickname ink stays clear of frame and membership badge', (
    tester,
  ) async {
    await tester.runAsync(() async {
      Future<({int width, int height, ByteData pixels})> raster(
        BitmapDescriptor icon,
      ) async {
        final codec = await ui.instantiateImageCodec(
          (icon as BytesMapBitmap).byteData,
        );
        final frame = await codec.getNextFrame();
        try {
          return (
            width: frame.image.width,
            height: frame.image.height,
            pixels: (await frame.image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!,
          );
        } finally {
          frame.image.dispose();
          codec.dispose();
        }
      }

      for (final mode in CosCircleThemeMode.values) {
        for (final character in ['', '當日角色']) {
          final palette = PixelMapPalette.forMode(mode);
          final short = await raster(
            await pixelPersonMarker(
              palette,
              nickname: 'A',
              characterName: character,
            ),
          );
          final long = await raster(
            await pixelPersonMarker(
              palette,
              nickname: '很長的使用者名稱 ABC 🐱',
              characterName: character,
            ),
          );
          final badge = await raster(
            await pixelPersonMarker(
              palette,
              nickname: '很長的使用者名稱 ABC 🐱',
              characterName: character,
              circleMember: true,
            ),
          );
          final dx = character.isEmpty ? 0 : 28,
              dy = character.isEmpty ? 0 : 26;
          var changed = 0;
          for (var y = 0; y < short.height; y++) {
            for (var x = 0; x < short.width; x++) {
              final footer =
                  x >= (dx + 8) * 2 &&
                  x < (dx + 48) * 2 &&
                  y >= (dy + 49) * 2 &&
                  y < (dy + 60) * 2;
              final i = (y * short.width + x) * 4;
              for (var c = 0; c < 4; c++) {
                if (short.pixels.getUint8(i + c) !=
                    long.pixels.getUint8(i + c)) {
                  expect(
                    footer,
                    isTrue,
                    reason: 'Nickname touched frame at $x,$y in $mode',
                  );
                  changed++;
                }
                if (footer) {
                  expect(
                    badge.pixels.getUint8(i + c),
                    long.pixels.getUint8(i + c),
                    reason: 'Badge covered nickname',
                  );
                }
              }
            }
          }
          expect(changed, greaterThan(0));
        }
      }
    });
  });

  testWidgets('self, peer, meeting and draft produce distinct themed PNGs', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final allThemes = <String>[];
      for (final mode in CosCircleThemeMode.values) {
        final icons = await PixelMapIcons.create(PixelMapPalette.forMode(mode));
        final encoded = [
          icons.self,
          icons.peer,
          icons.meeting,
          icons.draft,
        ].map((icon) => jsonEncode(icon.toJson())).toList();
        expect(encoded.toSet().length, 4);
        allThemes.add(encoded.join());
      }
      expect(allThemes.toSet().length, 3);
    });
  });
}
