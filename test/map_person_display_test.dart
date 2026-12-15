import 'package:coscircle/core/models/shared_location.dart';
import 'package:coscircle/features/current_event/presentation/map_person_display.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SharedLocation person({
    bool me = false,
    String outfit = 'outfit',
    String name = '角色',
  }) => SharedLocation(
    userId: 'peer',
    nickname: '同好',
    role: 'coser',
    latitude: 25,
    longitude: 121,
    sharedAt: DateTime.utc(2026),
    dayIndex: 2,
    avatarUrl: 'avatar',
    outfitImageUrl: outfit,
    characterName: name,
    isMe: me,
  );
  test('avatar mode uses profile images for self and peers', () {
    for (final visual in [
      mapPersonVisual(person(), MapPersonDisplayMode.avatar),
      mapPersonVisual(person(me: true), MapPersonDisplayMode.avatar),
    ]) {
      expect(visual, (imageUrl: 'avatar', characterName: ''));
    }
  });
  test(
    'character mode uses only the selected outfit; a missing outfit stays empty for the role marker',
    () {
      expect(
        mapPersonVisual(person(name: ' 初音ミク '), MapPersonDisplayMode.character),
        (imageUrl: 'outfit', characterName: '初音ミク'),
      );
      expect(
        mapPersonVisual(
          person(outfit: '', name: ''),
          MapPersonDisplayMode.character,
        ),
        (imageUrl: '', characterName: ''),
      );
    },
  );
  test('own character marker uses the outfit and character bubble too', () {
    expect(mapPersonVisual(person(me: true), MapPersonDisplayMode.character), (
      imageUrl: 'outfit',
      characterName: '角色',
    ));
    expect(
      mapPersonVisual(
        person(me: true, outfit: ''),
        MapPersonDisplayMode.character,
      ),
      (imageUrl: '', characterName: '角色'),
    );
  });
  test('missing-image role marks use event identities', () {
    expect(mapPersonRoleMark('photographer'), '攝');
    expect(mapPersonRoleMark('coser'), 'C');
    expect(mapPersonRoleMark('passerby'), '路');
    expect(mapPersonRoleMark('manager'), '馬');
    expect(mapPersonRoleMark('unknown'), '路');
  });
}
