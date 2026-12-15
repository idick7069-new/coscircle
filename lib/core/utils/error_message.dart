import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

String userFacingError(Object error) {
  final source = error is Exception ? error.toString() : '$error';
  final cleaned = source
      .replaceFirst(RegExp(r'^Exception:\s*'), '')
      .replaceFirst(RegExp(r'^DioException\s*\[.*?\]:\s*'), '')
      .trim();
  if (error is TimeoutException) return '連線逾時，請稍後再試';
  if (error is SocketException) return '無法連線，請確認網路或後端服務';
  if (error is DioException) return _dioMessage(error);
  if (cleaned.contains('connection refused') ||
      cleaned.contains('Connection refused')) {
    return '後端服務沒有回應，請確認伺服器是否啟動';
  }
  if (cleaned.contains('No route to host')) {
    return '找不到後端主機，請確認手機與電腦在同一個 Wi-Fi';
  }
  if (cleaned.contains('connectionTimeout') || cleaned.contains('timeout')) {
    return '連線逾時，請稍後再試';
  }
  return cleaned.isEmpty ? '操作失敗，請稍後再試' : cleaned;
}

String _dioMessage(DioException error) {
  if (error.error is TimeoutException) return '連線逾時，請稍後再試';
  if (error.message == '登入狀態暫時無法讀取，請稍後重試') return error.message!;
  final statusCode = error.response?.statusCode;
  final data = error.response?.data;
  if (data is Map && data['error'] != null) {
    return _apiCodeMessage(data['error'].toString());
  }

  if (statusCode == 401) return '登入狀態已失效，請重新登入';
  if (statusCode == 403) return '沒有操作權限';
  if (statusCode == 404) return '找不到資料或後端 API 尚未更新';
  if (statusCode == 409) return '資料已存在，請換一個內容再試';
  if (statusCode != null && statusCode >= 500) {
    return '伺服器暫時發生問題，請稍後再試';
  }

  return switch (error.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => '連線逾時，請稍後再試',
    DioExceptionType.connectionError => '無法連線，請確認網路或後端服務',
    DioExceptionType.badCertificate => '連線憑證異常，請確認伺服器設定',
    DioExceptionType.cancel => '操作已取消',
    _ => '操作失敗，請稍後再試',
  };
}

String _apiCodeMessage(String code) {
  return switch (code) {
    'feed_post_not_found' => '這篇貼文已移除，或目前沒有查看權限',
    'feed_comment_not_found' => '這則留言已移除，或目前沒有查看權限',
    'feed_comments_closed' => '作者已關閉留言',
    'feed_owner_required' => '只有內容作者或貼文作者可以執行這個操作',
    'feed_image_not_owned' => '請使用自己上傳的照片',
    'booking_required' => '請先建立這一天的預定',
    'booking_visibility_restricted' => '這筆預定限定小圈圈，分享到動態也必須維持限制',
    'feed_circle_not_found' => '找不到可分享的小圈圈，請確認你仍是成員',
    'empty_feed_post' => '請寫一些內容或加入照片',
    'invalid_feed_text' => '內容超過字數上限，請縮短後再試',
    'invalid_feed_images' => '每篇最多四張照片，請確認照片格式',
    'invalid_email_or_password' || 'invalid_credentials' => 'Email 或密碼不正確',
    'email_already_registered' => '這個 Email 已經註冊過',
    'invalid_email' => '請輸入有效信箱',
    'invalid_new_password' => '新密碼須為 8 至 1024 個字元',
    'invalid_or_expired_email_link' => '連結已失效或使用過，請重新申請',
    'email_resend_cooldown' => '寄信請求過於頻繁，請稍後再試（每日最多 6 封）',
    'account_mail_unavailable' => '寄信服務暫時無法使用，請稍後再試；既有帳號仍可登入',
    'invalid_social_login' => '社群登入資料不完整',
    'invalid_social_token' => '社群登入授權已失效，請重新授權',
    'invalid_apple_credential' || 'invalid_apple_token' => 'Apple 授權未完成，請重新登入',
    'invalid_apple_challenge' => 'Apple 驗證已逾時或使用過，請重新操作',
    'apple_login_not_configured' => 'Apple 登入尚未啟用，請先使用其他登入方式',
    'apple_login_unavailable' => 'Apple 登入服務暫時無法連線，請稍後再試',
    'apple_identity_already_linked' =>
      '這個 Apple 帳號已綁定其他帳號，或目前帳號已綁定不同的 Apple 帳號',
    'apple_reauthentication_required' => 'Apple 身分驗證未通過，請使用目前帳號綁定的 Apple 帳號重試',
    'apple_revocation_unavailable' => '暫時無法撤銷 Apple 授權，帳號尚未刪除，請稍後再試',
    'line_login_not_configured' => 'LINE 登入尚未啟用，請先使用 Email 登入',
    'line_link_session_changed' => '登入帳號已變更，請回到登入方式重新綁定 LINE',
    'line_login_expired' => 'LINE 授權已逾時，請重新操作',
    'invalid_line_state' => 'LINE 登入驗證未完成，請重新授權',
    'invalid_login_origin' => '請從 CosCircle 正式網站登入',
    'line_login_unavailable' => 'LINE 登入服務暫時無法連線，請稍後再試',
    'account_suspended' => '此帳號已停權，請聯絡管理員',
    'secure_transport_required' => '登入與綁定需要安全的 HTTPS 連線',
    'email_login_required' => '目前沒有可用的 Email／密碼，無法解綁 LINE',
    'reauthentication_required' => '請輸入目前帳號正確的 Email 登入密碼',
    'invalid_confirmation' => '請輸入 DELETE 並確認刪除帳號',
    'last_admin' => '請先指定另一位管理員，再刪除帳號或移除管理員權限',
    'account_deletion_unavailable' => '帳號刪除暫時無法完成，請稍後重試或聯絡管理員',
    'legal_acceptance_required' => '請回到首頁閱讀並同意服務條款與隱私政策',
    'invalid_legal_acceptance' => '請閱讀並勾選同意服務條款與隱私政策',
    'legal_version_mismatch' => '條款已有更新，請重新載入後閱讀',
    'protected_admin_account' => '請透過使用者管理處理管理員帳號',
    'line_identity_already_linked' => '此 LINE 已綁定其他帳號，或目前帳號已綁定另一個 LINE；未進行任何合併',
    'social_identity_conflict' => '登入資料已存在，請重新登入；若仍失敗請聯絡管理員',
    'authentication_required' => '請先登入',
    'admin_required' => '需要管理員權限',
    'event_name_required' => '請輸入活動名稱',
    'event_venue_required' => '請輸入活動地點',
    'invalid_date' => '日期格式不正確',
    'end_before_start' => '結束日期不能早於開始日期',
    'invalid_image_size' => '圖片大小不可超過限制',
    'invalid_image' || 'invalid_image_bytes' => '圖片格式不正確',
    'invalid_booking_role' => '請選擇有效的活動身份',
    'invalid_day_index' => '活動日期選擇不正確',
    'invalid_latitude' || 'invalid_longitude' => '位置座標不正確，請重新定位',
    'invalid_meetup_time' => '集合時間格式不正確，請重新選擇',
    'meetup_time_not_today' => '集合時間必須是今天，請重新選擇',
    'meetup_time_in_past' => '集合時間已過，請選擇今天稍後的時間',
    'walking_routes_daily_limit' => '今天的路線查詢已達上限，位置分享仍可正常使用',
    'walking_routes_rate_limit' => '請稍等 30 秒再重新計算路線',
    'walking_routes_unavailable' => '目前無法規劃路線，請稍後重試',
    'walking_target_unavailable' ||
    'walking_event_unavailable' => '目的地已無法查看，請更新地圖後重試',
    'walking_target_changed' => '目的地已移動，請重新選擇並規劃路線',
    'walking_route_not_found' => '找不到可用步行路線，請依現場指示行走',
    'invalid_walking_route' => '路線資料不正確，請重新選擇目的地',
    'rate_limit_exceeded' => '操作太頻繁，請稍後再試',
    'recognition_pending_exists' => '已送出認親通知，請等對方回覆或 5 分鐘後再試',
    'recognition_declined_cooldown' => '對方剛表示不方便，請稍後再試',
    'recognition_hourly_limit' => '認親通知太頻繁，請晚點再試',
    'recognition_request_not_found' => '這則認親通知已過期或已被回覆',
    'event_booking_required' => '請先加入這一天的活動再使用現場功能',
    'location_share_expired' => '位置分享已停止或到期，請重新分享位置',
    'event_sync_busy' => '已有同步任務正在啟動，請稍後重新讀取進度',
    'event_ended' => '此日期已結束，無法新增、修改或取消預定',
    'nickname_required' => '請輸入暱稱',
    'circle_owner_cannot_leave' => '建立者需解散小圈圈，才能移除整個圈圈',
    'circle_not_found' => '找不到小圈圈，邀請可能已失效',
    'circle_membership_required' => '請先加入這個小圈圈',
    'circle_name_required' => '請輸入小圈圈名稱',
    'internal_server_error' => '伺服器暫時發生問題，請稍後再試',
    'target_not_available_for_event_day' => '對方沒有加入這一天的活動',
    'cannot_recognize_self' => '不能對自己發認親通知',
    'user_unavailable' => '目前無法對這位使用者操作',
    'cannot_friend_self' => '不能對自己送出戳友邀請',
    'invalid_friend_introduction' => '請輸入 1 至 200 字的自我介紹',
    'invalid_friend_event' => '場次或日期已失效，請重新選擇',
    'friend_request_not_found' => '邀請已處理或失效，請重新整理',
    'invalid_friend_action' => '請選擇確認或忽略邀請',
    'cors_origin_not_allowed' => '目前來源不允許連線，請確認後端 CORS 設定',
    _ => '操作失敗，請稍後再試',
  };
}
