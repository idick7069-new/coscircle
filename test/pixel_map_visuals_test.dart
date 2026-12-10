import 'dart:convert';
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
