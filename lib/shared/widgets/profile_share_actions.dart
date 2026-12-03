import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/utils/profile_qr_image.dart';

class ProfileShareActions extends StatefulWidget {
  const ProfileShareActions({
    super.key,
    required this.url,
    required this.nickname,
  });
  final String url, nickname;
  @override
  State<ProfileShareActions> createState() => _ProfileShareActionsState();
}

class _ProfileShareActionsState extends State<ProfileShareActions> {
  bool _sharing = false;
  Future<void> _share({required bool withQr}) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      final bytes = withQr ? await profileQrImage(widget.url) : null;
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          title: '${widget.nickname}的 Cos 名片',
          text: '${widget.nickname}的 CosCircle 名片\n${widget.url}',
          files: bytes == null
              ? null
              : [XFile.fromData(bytes, mimeType: 'image/png')],
          fileNameOverrides: bytes == null
              ? null
              : ['coscircle-profile-qr.png'],
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('分享失敗，請稍後再試')));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton.icon(
        onPressed: _sharing ? null : () => _share(withQr: true),
        icon: const Icon(Icons.ios_share),
        label: Text(_sharing ? '準備分享中…' : '分享連結與 QRCode 圖片'),
      ),
      TextButton.icon(
        onPressed: _sharing ? null : () => _share(withQr: false),
        icon: const Icon(Icons.link),
        label: const Text('只分享連結'),
      ),
    ],
  );
}
