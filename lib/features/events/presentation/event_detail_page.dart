import '../../../shared/widgets/photo_preview.dart';
import 'package:flutter/material.dart';
import '../../../core/config/app_environment.dart';
import '../../safety/presentation/report_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/utils/user_action.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/models/event.dart';
import '../../../core/models/event_day_item.dart';
import '../../../core/models/participant.dart';
import '../../../core/providers/event_providers.dart';
import '../../../core/repositories/event_repository.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/event_day_display.dart';
import '../../../core/utils/picked_image_provider.dart';
import '../../../core/utils/participant_role_style.dart';
import '../../../shared/widgets/app_page.dart';
import '../../../shared/widgets/cos_ui.dart';
import '../../../shared/widgets/mimi_mascot.dart';
import '../../social/presentation/friendship_widgets.dart'
    show refreshFriendships;
import 'event_booking_share_page.dart';
import 'event_booking_sheet.dart';

final eventDetailProvider = FutureProvider.autoDispose
    .family<CosEvent?, String>((ref, eventId) async {
      final events = await ref.watch(eventsProvider.future);
      return events.where((item) => item.id == eventId).firstOrNull;
    });

class EventDetailPage extends ConsumerWidget {
  const EventDetailPage({super.key, required this.eventId});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventDetailProvider(eventId));
    final participants = ref.watch(eventParticipantsProvider(eventId));

    return AppPage(
      appBar: AppBar(
        title: const Text('活動詳細'),
        actions: [
          IconButton(
            tooltip: '本場動態',
            onPressed: () => context.push('/events/$eventId/feed'),
            icon: const Icon(Icons.dynamic_feed_outlined),
          ),
          IconButton(
            tooltip: '重新整理',
            onPressed: () {
              ref.invalidate(eventDetailProvider(eventId));
              ref.invalidate(eventParticipantsProvider(eventId));
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      child: event.when(
        data: (value) {
          if (value == null) {
            return const Center(child: Text('找不到活動資料'));
          }
          return ListView(
            children: [
              _EventDetailHero(event: value),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final day in expandEventDays([value]))
                      OutlinedButton.icon(
                        key: ValueKey('detail-booking-${day.dayIndex}'),
                        onPressed:
                            day.status(DateTime.now()) == EventStatus.ended
                            ? null
                            : () => showEventBookingSheet(
                                context,
                                ref,
                                value,
                                dayIndex: day.dayIndex,
                              ),
                        icon: Icon(
                          day.isJoined
                              ? Icons.edit_calendar_outlined
                              : Icons.event_available_outlined,
                        ),
                        label: Text(
                          '${DateFormat('MM/dd').format(day.date)} · D${day.dayIndex} · ${day.status(DateTime.now()) == EventStatus.ended
                              ? '已結束'
                              : day.isJoined
                              ? '修改預定'
                              : '我會去'}',
                        ),
                      ),
                  ],
                ),
              ),
              _InfoGrid(
                rows: [
                  _InfoRow.text('活動日期', _dateText(value)),
                  _InfoRow.text('活動地點', value.venue),
                  _InfoRow.text('詳細地址', value.detailedAddress),
                  _InfoRow.text('分類', value.category),
                  _InfoRow.text(
                    '狀態',
                    _statusText(value.status(DateTime.now())),
                  ),
                  _InfoRow.text('來源', value.sourceName),
                  _InfoRow.widget(
                    '原活動網址',
                    value.sourceUrl.isEmpty
                        ? const Text('未提供')
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: () => kIsWeb
                                  ? runUserAction(context, () async {
                                      if (!await launchUrl(
                                        Uri.parse(value.sourceUrl),
                                        mode: LaunchMode.externalApplication,
                                      )) {
                                        throw Exception('無法開啟活動來源');
                                      }
                                    })
                                  : Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => EventSourceWebViewPage(
                                          title: value.name,
                                          url: value.sourceUrl,
                                        ),
                                      ),
                                    ),
                              icon: const Icon(Icons.open_in_browser),
                              label: const Text('開啟原活動頁'),
                            ),
                          ),
                  ),
                  _InfoRow.text('費用', value.fee.isEmpty ? '未提供' : value.fee),
                  _InfoRow.text(
                    '主辦',
                    value.organizer.isEmpty ? '未提供' : value.organizer,
                  ),
                  _InfoRow.text('已加入', value.isJoined ? '是' : '否'),
                  _InfoRow.text(
                    '關注者參與',
                    value.hasFollowedParticipants ? '有' : '無',
                  ),
                  _InfoRow.text('小圈圈參與', value.hasCircleMembers ? '有' : '無'),
                ],
              ),
              const SizedBox(height: 16),
              CosCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('活動說明', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text(
                      value.description.isEmpty ? '未提供活動說明' : value.description,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _ParticipantsSection(
                event: value,
                eventId: eventId,
                participants: participants,
              ),
            ],
          );
        },
        error: (error, stack) => _EventDetailStateCard(
          icon: Icons.wifi_off_outlined,
          title: '活動載入失敗',
          message: userFacingError(error),
          actionLabel: '重新整理',
          onAction: () => ref.invalidate(eventDetailProvider(eventId)),
        ),
        loading: () => const _EventDetailLoadingCard(),
      ),
    );
  }
}

class _EventDetailLoadingCard extends StatelessWidget {
  const _EventDetailLoadingCard();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight * 0.45).clamp(180.0, 320.0),
            ),
            child: MimiLoading(
              scene: MimiScene.reading,
              label: '希希正在查看活動…',
              compact: constraints.maxHeight < 500,
            ),
          ),
        ],
      ),
    );
  }
}

class _EventDetailStateCard extends StatelessWidget {
  const _EventDetailStateCard({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        CosGradientPanel(
          icon: icon,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CosIconBubble(icon: icon, color: scheme.primary, size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(message, style: Theme.of(context).textTheme.bodyMedium),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.refresh),
                  label: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoGrid extends StatelessWidget {
  const _InfoGrid({required this.rows});

  final List<_InfoRow> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CosCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 340) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _InfoLabel(label: row.label),
                        const SizedBox(height: 4),
                        row.child,
                      ],
                    );
                  }
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(
                        alpha: 0.18,
                      ),
                      borderRadius: BorderRadius.circular(CosUi.radiusSm),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 92,
                            child: _InfoLabel(label: row.label),
                          ),
                          Expanded(child: row.child),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoLabel extends StatelessWidget {
  const _InfoLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w800,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _EventDetailHero extends StatelessWidget {
  const _EventDetailHero({required this.event});

  final CosEvent event;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final imageProvider = pickedImageProvider(event.imageUrl);
    final status = event.status(DateTime.now());
    return CosCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(CosUi.radiusLg),
            ),
            child: AspectRatio(
              aspectRatio: 1.7,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imageProvider == null)
                    const Center(
                      child: MimiMascot(
                        scene: MimiScene.reading,
                        size: 48,
                        animate: false,
                      ),
                    )
                  else
                    PhotoPreview(
                      image: imageProvider,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) =>
                          progress == null
                          ? child
                          : const Center(
                              child: MimiMascot(
                                scene: MimiScene.reading,
                                size: 48,
                                animate: false,
                              ),
                            ),
                      errorBuilder: (context, error, stackTrace) =>
                          const Center(
                            child: MimiMascot(
                              scene: MimiScene.reading,
                              size: 48,
                              animate: false,
                            ),
                          ),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.64),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 14,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        CosBadge(
                          label: _statusText(status),
                          highlighted: status == EventStatus.active,
                          color: status == EventStatus.active
                              ? scheme.secondary
                              : scheme.tertiary,
                        ),
                        CosBadge(label: event.category, color: scheme.primary),
                        if (event.isJoined)
                          const CosBadge(
                            label: '已加入',
                            icon: Icons.check_circle,
                            highlighted: true,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eventDisplayName(event),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final metas = [
                      _HeroMeta(
                        icon: Icons.calendar_month_outlined,
                        text: _dateText(event),
                      ),
                      _HeroMeta(icon: Icons.place_outlined, text: event.venue),
                    ];
                    if (constraints.maxWidth < 360) {
                      return Column(
                        children: [
                          for (final meta in metas) ...[
                            meta,
                            if (meta != metas.last) const SizedBox(height: 8),
                          ],
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: metas.first),
                        const SizedBox(width: 10),
                        Expanded(child: metas.last),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroMeta extends StatelessWidget {
  const _HeroMeta({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        CosIconBubble(icon: icon, size: 34),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _InfoRow {
  const _InfoRow._({required this.label, required this.child});

  factory _InfoRow.text(String label, String value) {
    return _InfoRow._(label: label, child: Text(value));
  }

  factory _InfoRow.widget(String label, Widget child) {
    return _InfoRow._(label: label, child: child);
  }

  final String label;
  final Widget child;
}

class EventSourceWebViewPage extends StatefulWidget {
  const EventSourceWebViewPage({
    super.key,
    required this.title,
    required this.url,
  });

  final String title;
  final String url;

  @override
  State<EventSourceWebViewPage> createState() => _EventSourceWebViewPageState();
}

class _EventSourceWebViewPageState extends State<EventSourceWebViewPage> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(child: WebViewWidget(controller: _controller)),
    );
  }
}

String _dateText(CosEvent event) {
  if (event.startDate == event.endDate) {
    return DateFormat('yyyy/MM/dd E', 'zh_TW').format(event.startDate);
  }
  return '${DateFormat('yyyy/MM/dd').format(event.startDate)} - ${DateFormat('yyyy/MM/dd').format(event.endDate)}';
}

String _statusText(EventStatus status) {
  return switch (status) {
    EventStatus.ended => '已結束',
    EventStatus.active => '正在進行',
    EventStatus.upcoming => '尚未到來',
  };
}

class _ParticipantsSection extends ConsumerWidget {
  const _ParticipantsSection({
    required this.event,
    required this.eventId,
    required this.participants,
  });

  final CosEvent event;
  final String eventId;
  final AsyncValue<List<EventParticipant>> participants;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return participants.when(
      data: (items) {
        final myBookings = items.where((item) => item.isMe).toList();
        final participantCount = items
            .map((item) => item.userId)
            .toSet()
            .length;
        final followedCount = items
            .where((item) => item.isFollowed)
            .map((item) => item.userId)
            .toSet()
            .length;
        final circleSignals = items
            .where((item) => item.userId.isNotEmpty && !item.isMe)
            .map((item) => item.userId)
            .toSet()
            .length;
        final days = items.map((item) => item.dayIndex).toSet().toList()
          ..sort();
        final scheme = Theme.of(context).colorScheme;
        return CosCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CosSectionHeader(
                title: '現場同好',
                subtitle: '看誰會去、要出什麼角色，先找到可以開話題的人',
                icon: Icons.diversity_3_outlined,
                trailing: CosBadge(
                  label: '$participantCount 位',
                  icon: Icons.people_outline,
                  highlighted: true,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: CosMetricTile(
                      icon: Icons.person_pin_circle_outlined,
                      label: '關注者',
                      value: '$followedCount',
                      color: scheme.secondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: CosMetricTile(
                      icon: Icons.badge_outlined,
                      label: '可查看名片',
                      value: '$circleSignals',
                      color: scheme.tertiary,
                    ),
                  ),
                ],
              ),
              if (myBookings.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => EventBookingSharePage(
                            event: event,
                            bookings: myBookings,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.image_outlined),
                    label: const Text('產生預訂分享圖'),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (items.isEmpty)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.45,
                    ),
                    borderRadius: BorderRadius.circular(CosUi.radiusMd),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Row(
                      children: [
                        MimiMascot(size: 36, animate: false),
                        SizedBox(width: 12),
                        Expanded(child: Text('目前沒有可顯示的預定。')),
                      ],
                    ),
                  ),
                ),
              for (final dayIndex in days) ...[
                Text(
                  'D$dayIndex · ${DateFormat('MM/dd', 'zh_TW').format(event.startDate.add(Duration(days: dayIndex - 1)))} · ${items.where((item) => item.dayIndex == dayIndex).map((item) => item.userId).toSet().length} 位',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final participant in items.where(
                      (item) => item.dayIndex == dayIndex,
                    ))
                      _ParticipantAvatar(
                        participant: participant,
                        onTap: () =>
                            _showParticipantSheet(context, ref, participant),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ],
          ),
        );
      },
      error: (error, stack) => _ParticipantPanelMessage(
        icon: Icons.wifi_off_outlined,
        message: '參加者載入失敗：${userFacingError(error)}',
      ),
      loading: () => const _ParticipantsLoadingPanel(),
    );
  }

  Future<void> _showParticipantSheet(
    BuildContext context,
    WidgetRef ref,
    EventParticipant participant,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.86,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(16),
              children: [
                const _SheetGrabber(),
                Text(
                  'D${participant.dayIndex} · ${DateFormat('yyyy/MM/dd', 'zh_TW').format(event.startDate.add(Duration(days: participant.dayIndex - 1)))}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                _ParticipantSheetHeader(
                  participant: participant,
                  roleText: _roleText(participant),
                ),
                if (participant.message.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _ParticipantMessageCard(message: participant.message),
                ],
                if (participant.outfitImageUrl.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _ParticipantOutfitPreview(participant: participant),
                ],
                const SizedBox(height: 16),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.32,
                    ),
                    borderRadius: BorderRadius.circular(CosUi.radiusMd),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final followButton = FilledButton.icon(
                          onPressed: participant.isMe
                              ? null
                              : () async {
                                  if (participant.isFollowed) {
                                    await ref
                                        .read(eventRepositoryProvider)
                                        .unfollowUser(participant.userId);
                                  } else {
                                    await ref
                                        .read(eventRepositoryProvider)
                                        .followUser(participant.userId);
                                  }
                                  refreshFriendships(ref);
                                  if (context.mounted) Navigator.pop(context);
                                },
                          icon: Icon(
                            participant.isFollowed
                                ? Icons.person_remove
                                : Icons.person_add,
                          ),
                          label: Text(participant.isFollowed ? '取消關注' : '關注'),
                        );
                        final detailButton = OutlinedButton.icon(
                          onPressed: () {
                            if (participant.publicCode.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('尚未取得分享碼')),
                              );
                              return;
                            }
                            Navigator.of(context).pop();
                            context.push(
                              Uri(
                                path: '/profiles/${participant.publicCode}',
                                queryParameters: {
                                  'eventId': eventId,
                                  'dayIndex': '${participant.dayIndex}',
                                },
                              ).toString(),
                            );
                          },
                          icon: const Icon(Icons.info_outline),
                          label: const Text('詳細資料'),
                        );
                        if (constraints.maxWidth < 330) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              followButton,
                              const SizedBox(height: 8),
                              detailButton,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: followButton),
                            const SizedBox(width: 12),
                            Expanded(child: detailButton),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                if (!participant.isMe) ...[
                  const SizedBox(height: 10),
                  if (accountSafetyEnabled)
                    OutlinedButton.icon(
                      onPressed: () => showReportSheet(
                        context,
                        targetType: 'booking',
                        targetUserId: participant.userId,
                        eventId: int.tryParse(eventId),
                        dayIndex: participant.dayIndex,
                        targetLabel:
                            '${participant.nickname} 的 D${participant.dayIndex} 預定',
                      ),
                      icon: const Icon(Icons.flag_outlined),
                      label: const Text('檢舉這筆預定'),
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => CosSafetyConfirmDialog(
                            title: '封鎖 ${participant.nickname}？',
                            message: '封鎖後對方將看不到你的個人資訊、場次預定與現場訊號，也不能再關注你。',
                            actionLabel: '封鎖',
                            icon: Icons.block_outlined,
                            destructive: true,
                          ),
                        );
                        if (confirmed != true) return;
                        await ref
                            .read(eventRepositoryProvider)
                            .blockUser(participant.userId);
                        refreshFriendships(ref);
                        if (!context.mounted) return;
                        Navigator.of(context).pop();
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(const SnackBar(content: Text('已封鎖使用者')));
                      },
                      icon: const Icon(Icons.block_outlined),
                      label: const Text('封鎖此使用者'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  String _roleText(EventParticipant participant) {
    final label = participantRoleLabel(participant.role);
    if (participant.role != 'coser') {
      return label;
    }
    final details = [
      if (participant.workName.isNotEmpty) participant.workName,
      if (participant.characterName.isNotEmpty) participant.characterName,
    ];
    if (details.isEmpty) return label;
    return '$label / ${details.join(' / ')}';
  }
}

class _SheetGrabber extends StatelessWidget {
  const _SheetGrabber();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        width: 42,
        height: 5,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: scheme.outlineVariant,
          borderRadius: BorderRadius.circular(CosUi.radiusMd),
        ),
      ),
    );
  }
}

class _ParticipantSheetHeader extends StatelessWidget {
  const _ParticipantSheetHeader({
    required this.participant,
    required this.roleText,
  });

  final EventParticipant participant;
  final String roleText;

  @override
  Widget build(BuildContext context) {
    final roleColor = participantRoleColor(participant.role);
    final scheme = Theme.of(context).colorScheme;
    return CosGradientPanel(
      icon: Icons.badge_outlined,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: roleColor, shape: BoxShape.circle),
            child: MimiAvatar(
              radius: 32,
              backgroundColor: scheme.primaryContainer,
              image: pickedImageProvider(participant.avatarUrl),
              label: participant.nickname,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CosBadge(
                  label: participant.isMe ? '你的預定' : '現場同好',
                  icon: participant.isMe
                      ? Icons.check_circle_outline
                      : Icons.diversity_3_outlined,
                  color: roleColor,
                  highlighted: true,
                ),
                const SizedBox(height: 8),
                Text(
                  participant.nickname,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Text(
                  roleText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ParticipantMessageCard extends StatelessWidget {
  const _ParticipantMessageCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.36),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CosIconBubble(
              icon: Icons.chat_bubble_outline,
              color: scheme.secondary,
              size: 34,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ParticipantOutfitPreview extends StatelessWidget {
  const _ParticipantOutfitPreview({required this.participant});

  final EventParticipant participant;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(CosUi.radiusMd),
      child: PhotoPreview(
        image: pickedImageProvider(participant.outfitImageUrl)!,
        height: 220,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) =>
            Text('當天出的角：${participant.outfitImageUrl}'),
      ),
    );
  }
}

class _ParticipantsLoadingPanel extends StatelessWidget {
  const _ParticipantsLoadingPanel();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CosCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CosSectionHeader(
            title: '現場同好',
            subtitle: '正在整理同好預定與交流訊號',
            icon: Icons.diversity_3_outlined,
          ),
          const SizedBox(height: 14),
          const MimiLoading(
            scene: MimiScene.reading,
            label: '希希正在整理同好…',
            compact: true,
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final count = constraints.maxWidth < 320 ? 2 : 3;
              return Row(
                children: [
                  for (var index = 0; index < count; index += 1) ...[
                    _ParticipantSkeletonChip(color: scheme.primary),
                    if (index < count - 1) const SizedBox(width: 10),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          _ParticipantPanelMessage(
            icon: Icons.radar_outlined,
            message: '載入中，等等就能看到可開話題的人。',
          ),
        ],
      ),
    );
  }
}

class _ParticipantSkeletonChip extends StatelessWidget {
  const _ParticipantSkeletonChip({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(CosUi.radiusMd),
          border: Border.all(color: color.withValues(alpha: 0.12)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              const MimiMascot(
                scene: MimiScene.reading,
                size: 28,
                animate: false,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const SizedBox(height: 10),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ParticipantPanelMessage extends StatelessWidget {
  const _ParticipantPanelMessage({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(CosUi.radiusMd),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CosIconBubble(icon: icon, size: 34),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }
}

class _ParticipantAvatar extends StatelessWidget {
  const _ParticipantAvatar({required this.participant, required this.onTap});

  final EventParticipant participant;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final roleColor = participantRoleColor(participant.role);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 86,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: roleColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(CosUi.radiusMd),
            border: Border.all(color: roleColor.withValues(alpha: 0.28)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: roleColor,
                    shape: BoxShape.circle,
                  ),
                  child: MimiAvatar(
                    radius: 25,
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.primaryContainer,
                    image: pickedImageProvider(participant.avatarUrl),
                    label: participant.nickname,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  participant.nickname,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  participantRoleLabel(participant.role),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
