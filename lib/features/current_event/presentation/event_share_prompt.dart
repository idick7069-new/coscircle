import 'package:shared_preferences/shared_preferences.dart';

class EventSharePromptGate {
  // Keep the earlier storage key so existing dismissals still suppress reminders.
  String _key(String userId, String eventId, int dayIndex, String date) =>
      'nearby-share:v1:$userId:$eventId:$dayIndex:$date';

  Future<void> rememberShared({
    required String userId,
    required String eventId,
    required int dayIndex,
    required String date,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    final key = _key(userId, eventId, dayIndex, date);
    if (preferences.getBool(key) != true) {
      await preferences.setBool(key, true);
    }
  }

  static final _claiming = <String>{};
  Future<bool> claim({
    required String userId,
    required String eventId,
    required int dayIndex,
    required String date,
  }) async {
    final key = _key(userId, eventId, dayIndex, date);
    if (!_claiming.add(key)) return false;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (preferences.getBool(key) == true) return false;
      return await preferences.setBool(key, true);
    } finally {
      _claiming.remove(key);
    }
  }
}
