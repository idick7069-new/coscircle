import 'package:flutter/material.dart';
import '../../../../core/repositories/walking_route_repository.dart';
import '../../../../shared/widgets/cos_ui.dart';

class WalkingRoutePanel extends StatelessWidget {
  const WalkingRoutePanel({
    super.key,
    required this.label,
    required this.route,
    required this.loading,
    required this.issue,
    required this.onRefresh,
    required this.onClose,
  });
  final String label;
  final WalkingRoute? route;
  final bool loading;
  final String? issue;
  final VoidCallback onRefresh, onClose;
  @override
  Widget build(BuildContext context) => CosCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Icon(Icons.directions_walk),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            IconButton(
              tooltip: '結束路線',
              onPressed: onClose,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        if (loading) const LinearProgressIndicator(),
        Text(
          loading
              ? '正在規劃步行路線…'
              : issue ??
                    (route == null
                        ? '正在確認目的地…'
                        : '${route!.distanceMeters >= 1000 ? '${(route!.distanceMeters / 1000).toStringAsFixed(1)} 公里' : '${route!.distanceMeters.round()} 公尺'} · 約 ${(route!.durationSeconds / 60).ceil()} 分鐘'),
        ),
        if (route != null) ...[
          const SizedBox(height: 6),
          const Text(
            '路線由 Google 提供，可能未涵蓋部分人行道或步道，請依現場路況行走。',
            style: TextStyle(fontSize: 12),
          ),
          for (final warning in route!.warnings)
            Text(warning, style: const TextStyle(fontSize: 12)),
          const Text(
            '路線為這次查詢結果；目的地移動或權限變更時會結束。',
            style: TextStyle(fontSize: 12),
          ),
        ],
        if (!loading)
          TextButton.icon(
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh),
            label: const Text('重新規劃'),
          ),
      ],
    ),
  );
}
