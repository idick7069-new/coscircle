import 'package:flutter/material.dart';

/// Must finish before requesting the OS background-location permission.
Future<bool> confirmBackgroundLocationDisclosure(BuildContext context) async {
  final route = DialogRoute<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('允許背景位置分享？'),
      content: const SingleChildScrollView(
        child: Text(
          '開啟後，CosCircle 會收集並上傳你的精確位置，即使 App 已切到背景或螢幕鎖定，'
          '讓你選定的活動同好能在現場地圖找到你、方便集合。\n\n'
          '只有你主動分享時才會更新，只保留最新位置，不記錄移動路線、不用於廣告。'
          '你可選擇分享對象與 15、30 或 60 分鐘的期限，到期會停止；也可隨時在現場頁關閉。'
          'Android 會顯示持續定位通知。\n\n'
          '選擇「只用前景分享」或拒絕系統背景權限，仍可使用現場頁；離開 App 時停止更新。',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('只用前景分享'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('同意並設定權限'),
        ),
      ],
    ),
  );
  final result = await Navigator.of(context).push(route);
  await route.completed;
  return result == true;
}
