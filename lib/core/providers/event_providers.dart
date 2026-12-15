import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/event.dart';
import '../models/participant.dart';
import '../repositories/event_repository.dart';

final eventsProvider = FutureProvider.autoDispose<List<CosEvent>>((ref) {
  final result = Completer<List<CosEvent>>();
  final deadline = Timer(const Duration(seconds: 25), () {
    if (!result.isCompleted) result.completeError(TimeoutException('活動載入逾時'));
  });
  ref.onDispose(deadline.cancel);
  Future.sync(() => ref.watch(eventRepositoryProvider).fetchEvents()).then(
    (items) {
      deadline.cancel();
      if (!result.isCompleted) result.complete(items);
    },
    onError: (Object error, StackTrace stack) {
      deadline.cancel();
      if (!result.isCompleted) result.completeError(error, stack);
    },
  );
  return result.future;
}, retry: (retryCount, error) => null);

final eventParticipantsProvider = FutureProvider.autoDispose
    .family<List<EventParticipant>, String>((ref, eventId) {
      return ref.watch(eventRepositoryProvider).fetchParticipants(eventId);
    });

final selectedCurrentEventTargetProvider =
    NotifierProvider<SelectedCurrentEventTargetController, CurrentEventTarget?>(
      SelectedCurrentEventTargetController.new,
    );

class CurrentEventTarget {
  const CurrentEventTarget({required this.eventId, required this.dayIndex});

  final String eventId;
  final int dayIndex;
}

class SelectedCurrentEventTargetController
    extends Notifier<CurrentEventTarget?> {
  @override
  CurrentEventTarget? build() => null;

  void select(String eventId, {int dayIndex = 1}) {
    state = CurrentEventTarget(eventId: eventId, dayIndex: dayIndex);
  }
}
