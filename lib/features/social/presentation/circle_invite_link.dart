import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class CircleInviteLink extends StatelessWidget {
  const CircleInviteLink({super.key, required this.url, this.maxLines});

  final String url;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: SelectableText(
          url,
          maxLines: maxLines,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      IconButton(
        tooltip: '複製邀請網址',
        icon: const Icon(Icons.copy_outlined, size: 18),
        onPressed: () async {
          try {
            await Clipboard.setData(ClipboardData(text: url));
            if (!context.mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('已複製邀請網址')));
          } catch (_) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('無法複製，請長按網址手動複製')));
          }
        },
      ),
    ],
  );
}
