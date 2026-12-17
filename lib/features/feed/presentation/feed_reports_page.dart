import '../../../shared/widgets/photo_preview.dart';
import 'dart:convert';
import '../../../core/utils/picked_image_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/api_client.dart';
import '../../../core/repositories/feed_repository.dart';
import '../../../core/utils/error_message.dart';
import 'feed_page.dart';

final _reports = FutureProvider.autoDispose<List<Map<String, dynamic>>>((
  ref,
) async {
  ref.watch(feedSessionProvider);
  return ((await ref.watch(apiClientProvider).get('/admin/feed-reports')).data
          as List)
      .map((r) => Map<String, dynamic>.from(r as Map))
      .toList();
});

class FeedReportsPage extends ConsumerWidget {
  const FeedReportsPage({super.key});

  Future<void> _removePostById(BuildContext context, WidgetRef ref) async {
    var postId = '';
    final id = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('刪除指定貼文'),
          content: TextField(
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '貼文編號'),
            onChanged: (value) => setState(() => postId = value.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: RegExp(r'^[1-9]\d{0,19}$').hasMatch(postId)
                  ? () => Navigator.pop(dialogContext, postId)
                  : null,
              child: const Text('確認刪除'),
            ),
          ],
        ),
      ),
    );
    if (id == null || !context.mounted) return;
    try {
      await ref.read(feedRepositoryProvider).remove(id);
      if (!context.mounted) return;
      ref.invalidate(feedRevisionProvider);
      ref.invalidate(_reports);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已刪除貼文 #$id')));
    } catch (error) {
      if (context.mounted) feedError(context, error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: const Text('動態檢舉審核'),
      actions: [
        IconButton(
          tooltip: '依貼文編號刪除',
          onPressed: () => _removePostById(context, ref),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
    body: ref
        .watch(_reports)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, st) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(_reports),
              child: Text('重新載入：${userFacingError(e)}'),
            ),
          ),
          data: (rows) => RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(_reports);
              await ref.read(_reports.future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (rows.isEmpty) const Text('目前沒有動態檢舉'),
                for (final r in rows)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${r['id']} · ${r['commentId'] == null ? '貼文' : '留言'} · ${r['reason']}',
                          ),
                          Text('貼文 #${r['postId']}'),
                          Text(r['details']?.toString() ?? ''),
                          const SizedBox(height: 8),
                          _ReportEvidence(value: r['evidence']),
                          Text('狀態：${r['status']}'),
                          if (r['status'] == 'pending')
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final action in ['remove', 'dismiss'])
                                  TextButton(
                                    onPressed: () async {
                                      if (!await feedConfirm(
                                        context,
                                        action == 'remove'
                                            ? '移除被檢舉的內容？'
                                            : '不處分並結案？',
                                      )) {
                                        return;
                                      }
                                      try {
                                        await ref
                                            .read(apiClientProvider)
                                            .post(
                                              '/admin/feed-reports/${r['id']}/review',
                                              data: {'action': action},
                                            );
                                        ref.invalidate(_reports);
                                      } catch (e) {
                                        if (context.mounted) {
                                          feedError(context, e);
                                        }
                                      }
                                    },
                                    child: Text(
                                      action == 'remove' ? '移除內容並結案' : '不處分並結案',
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
  );
}

class _ReportEvidence extends StatelessWidget {
  const _ReportEvidence({required this.value});
  final Object? value;
  @override
  Widget build(BuildContext context) {
    Map<String, dynamic>? data;
    try {
      final parsed = value is String ? jsonDecode(value as String) : value;
      if (parsed is Map) data = Map<String, dynamic>.from(parsed);
    } catch (_) {}
    if (data == null) return const Text('證據已到期或已清除');
    final images = [
      ...(data['images'] as List? ?? []).map((x) => x.toString()),
      if ((data['outfitImageUrl']?.toString() ?? '').isNotEmpty)
        data['outfitImageUrl'].toString(),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(data['body']?.toString() ?? ''),
        for (final url in images)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PhotoPreview(
              image: pickedImageProvider(url)!,
              height: 200,
              fit: BoxFit.contain,
              errorBuilder: (_, e, st) => const Text('證據圖片已無法顯示'),
            ),
          ),
      ],
    );
  }
}
