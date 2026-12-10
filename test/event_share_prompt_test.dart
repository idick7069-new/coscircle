import 'package:coscircle/features/current_event/presentation/event_share_prompt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'once per account, event day and date, including parallel claims and app restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      Future<bool> claim(
        EventSharePromptGate gate, {
        String user = '1',
        int day = 1,
        String date = '2026-12-09',
      }) =>
          gate.claim(userId: user, eventId: 'event', dayIndex: day, date: date);
      final gate = EventSharePromptGate();
      expect(await Future.wait([claim(gate), claim(gate)]), [true, false]);
      expect(await claim(EventSharePromptGate()), false);
      expect(await claim(gate, user: '2'), true);
      expect(await claim(gate, day: 2), true);
      expect(await claim(gate, date: '2026-12-10'), true);
    },
  );
  test(
    'successful manual sharing prevents the reminder after stop or restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      await EventSharePromptGate().rememberShared(
        userId: 'u',
        eventId: 'event',
        dayIndex: 1,
        date: '2026-12-10',
      );
      expect(
        await EventSharePromptGate().claim(
          userId: 'u',
          eventId: 'event',
          dayIndex: 1,
          date: '2026-12-10',
        ),
        false,
      );
      expect(
        await EventSharePromptGate().claim(
          userId: 'u',
          eventId: 'other',
          dayIndex: 1,
          date: '2026-12-10',
        ),
        true,
      );
    },
  );
  test('keeps earlier declined reminder preferences', () async {
    SharedPreferences.setMockInitialValues({
      'nearby-share:v1:u:event:1:2026-12-10': true,
    });
    expect(
      await EventSharePromptGate().claim(
        userId: 'u',
        eventId: 'event',
        dayIndex: 1,
        date: '2026-12-10',
      ),
      false,
    );
  });
}
