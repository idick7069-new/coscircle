import '../../../core/models/shared_location.dart';

enum MapPersonDisplayMode {
  avatar('同好頭像'),
  character('出角圖片');

  const MapPersonDisplayMode(this.label);
  final String label;
}

String mapPersonRoleMark(String role) => switch (role.trim().toLowerCase()) {
  'photographer' => '攝',
  'coser' => 'C',
  'manager' => '馬',
  _ => '路',
};

({String imageUrl, String characterName}) mapPersonVisual(
  SharedLocation person,
  MapPersonDisplayMode mode,
) {
  if (mode == MapPersonDisplayMode.avatar) {
    return (imageUrl: person.avatarUrl.trim(), characterName: '');
  }
  return (
    imageUrl: person.outfitImageUrl.trim(),
    characterName: person.characterName.trim(),
  );
}
