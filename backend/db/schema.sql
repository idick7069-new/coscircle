CREATE TABLE users (
  onboarding_completed BOOLEAN NOT NULL DEFAULT FALSE,
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  provider VARCHAR(32) NOT NULL,
  provider_user_id VARCHAR(191) NOT NULL,
  public_code VARCHAR(64) NOT NULL,
  email VARCHAR(191) NULL,
  password_hash TEXT NULL,
  session_token VARCHAR(191) NULL,
  session_expires_at DATETIME NULL,
  is_test_account BOOLEAN NOT NULL DEFAULT FALSE,
  can_view_test_data BOOLEAN NOT NULL DEFAULT FALSE,
  is_admin BOOLEAN NOT NULL DEFAULT FALSE,
  account_status ENUM('active','suspended') NOT NULL DEFAULT 'active',
  nickname VARCHAR(80) NOT NULL,
  avatar_url TEXT NULL,
  facebook_url TEXT NULL,
  bio TEXT NULL,
  age VARCHAR(40) NULL,
  age_public BOOLEAN NOT NULL DEFAULT TRUE,
  regions_json TEXT NULL,
  travel_regions_json TEXT NULL,
  travel_same_region BOOLEAN NOT NULL DEFAULT FALSE,
  landmine TEXT NULL,
  gender VARCHAR(40) NOT NULL DEFAULT 'private',
  profile_roles_json TEXT NULL,
  other_photo_urls_json TEXT NULL,
  booking_visibility ENUM('public','circle') NOT NULL DEFAULT 'public',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uniq_provider_user (provider, provider_user_id),
  UNIQUE KEY uniq_user_public_code (public_code),
  UNIQUE KEY uniq_user_email (email),
  UNIQUE KEY uniq_session_token (session_token)
);

CREATE TABLE IF NOT EXISTS user_sessions (
  token_digest VARCHAR(191) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
  id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  user_id BIGINT UNSIGNED NOT NULL,
  account_key VARCHAR(191) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  created_at_ms BIGINT NOT NULL,
  last_seen_at_ms BIGINT NOT NULL,
  expires_at_ms BIGINT NOT NULL,
  revoked_at_ms BIGINT NULL,
  UNIQUE KEY uniq_user_session_id (id),
  KEY idx_user_session_account (user_id, expires_at_ms),
  CONSTRAINT fk_user_session_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE user_auth_identities (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  provider VARCHAR(32) NOT NULL,
  provider_user_id VARCHAR(191) NOT NULL,
  password_hash TEXT NULL,
  verified_at DATETIME NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uniq_auth_provider_subject (provider, provider_user_id),
  UNIQUE KEY uniq_auth_user_provider (user_id, provider),
  CONSTRAINT fk_auth_identity_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE works (
  is_test_work BOOLEAN NOT NULL DEFAULT FALSE,
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  name VARCHAR(255) NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uniq_work_name (name)
);

CREATE TABLE user_pit_works (
  user_id BIGINT UNSIGNED NOT NULL,
  work_id BIGINT UNSIGNED NOT NULL,
  depth ENUM('deep','shallow') NOT NULL DEFAULT 'deep',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, work_id),
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (work_id) REFERENCES works(id) ON DELETE CASCADE
);

CREATE TABLE events (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  source_key VARCHAR(191) UNIQUE NULL,
  is_test_event BOOLEAN NOT NULL DEFAULT FALSE,
  source_type TINYINT UNSIGNED NOT NULL DEFAULT 1,
  source_name VARCHAR(80) NOT NULL DEFAULT '同人誌中心',
  source_url TEXT NULL,
  image_url TEXT NULL,
  category VARCHAR(80) NOT NULL,
  name VARCHAR(255) NOT NULL,
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  venue VARCHAR(255) NOT NULL,
  detailed_address TEXT NULL,
  fee VARCHAR(80) NULL,
  organizer VARCHAR(255) NULL,
  description TEXT NULL,
  status ENUM('pending','approved','rejected') NOT NULL DEFAULT 'approved',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

CREATE TABLE friendships (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  user_low_id BIGINT UNSIGNED NOT NULL,
  user_high_id BIGINT UNSIGNED NOT NULL,
  requester_id BIGINT UNSIGNED NOT NULL,
  recipient_id BIGINT UNSIGNED NOT NULL,
  status ENUM('pending','ignored','accepted') NOT NULL DEFAULT 'pending',
  introduction VARCHAR(200) NOT NULL,
  event_id BIGINT UNSIGNED NULL,
  day_index INT UNSIGNED NULL,
  event_name VARCHAR(255) NULL,
  event_date DATE NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  accepted_at TIMESTAMP NULL,
  UNIQUE KEY uq_friend_pair (user_low_id, user_high_id),
  KEY idx_friend_inbox (recipient_id, status),
  KEY idx_friend_outbox (requester_id, status),
  FOREIGN KEY (user_low_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (user_high_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (requester_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (recipient_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE SET NULL
);

CREATE TABLE event_bookings (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  event_id BIGINT UNSIGNED NOT NULL,
  user_id BIGINT UNSIGNED NOT NULL,
  day_index INT UNSIGNED NOT NULL DEFAULT 1,
  role ENUM('photographer','coser','manager','self') NOT NULL,
  work_id BIGINT UNSIGNED NULL,
  character_name VARCHAR(120) NULL,
  outfit_image_url TEXT NULL,
  interaction_tags TEXT NULL,
  available_time VARCHAR(120) NULL,
  presence_status VARCHAR(40) NOT NULL DEFAULT 'open',
  message TEXT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uniq_event_user_day (event_id, user_id, day_index),
  FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (work_id) REFERENCES works(id) ON DELETE SET NULL
);

CREATE TABLE follows (
  follower_user_id BIGINT UNSIGNED NOT NULL,
  followed_user_id BIGINT UNSIGNED NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (follower_user_id, followed_user_id),
  FOREIGN KEY (follower_user_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (followed_user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE user_blocks (
  blocker_user_id BIGINT UNSIGNED NOT NULL,
  blocked_user_id BIGINT UNSIGNED NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (blocker_user_id, blocked_user_id),
  FOREIGN KEY (blocker_user_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (blocked_user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE circles (
  is_test_circle BOOLEAN NOT NULL DEFAULT FALSE,
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  owner_user_id BIGINT UNSIGNED NOT NULL,
  name VARCHAR(120) NOT NULL,
  description TEXT NULL,
  invite_code VARCHAR(40) NOT NULL UNIQUE,
  invite_url TEXT NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE circle_members (
  circle_id BIGINT UNSIGNED NOT NULL,
  user_id BIGINT UNSIGNED NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (circle_id, user_id),
  FOREIGN KEY (circle_id) REFERENCES circles(id) ON DELETE CASCADE,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE shared_locations (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  event_id BIGINT UNSIGNED NOT NULL,
  day_index INT UNSIGNED NOT NULL DEFAULT 1,
  user_id BIGINT UNSIGNED NOT NULL,
  latitude DECIMAL(10, 7) NOT NULL,
  longitude DECIMAL(10, 7) NOT NULL,
  visibility ENUM('public','followed','circle') NOT NULL DEFAULT 'circle',
  shared_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  expires_at TIMESTAMP NULL,
  UNIQUE KEY uniq_latest_location (event_id, user_id),
  KEY idx_shared_locations_event_day_expiry (event_id, day_index, expires_at),
  FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE event_meeting_points (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  event_id BIGINT UNSIGNED NOT NULL,
  circle_id BIGINT UNSIGNED NOT NULL,
  creator_user_id BIGINT UNSIGNED NOT NULL,
  latitude DECIMAL(10, 7) NOT NULL,
  longitude DECIMAL(10, 7) NOT NULL,
  description TEXT NULL,
  meet_at DATETIME NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
  FOREIGN KEY (circle_id) REFERENCES circles(id) ON DELETE CASCADE,
  FOREIGN KEY (creator_user_id) REFERENCES users(id) ON DELETE CASCADE,
  KEY idx_event_meeting_points_event (event_id),
  KEY idx_event_meeting_points_circle (circle_id)
);

CREATE TABLE event_recognition_requests (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  event_id BIGINT UNSIGNED NOT NULL,
  day_index INT UNSIGNED NOT NULL DEFAULT 1,
  requester_user_id BIGINT UNSIGNED NOT NULL,
  target_user_id BIGINT UNSIGNED NOT NULL,
  status ENUM('pending','accepted','declined','expired','cancelled') NOT NULL DEFAULT 'pending',
  response_message VARCHAR(80) NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  expires_at TIMESTAMP NULL,
  responded_at TIMESTAMP NULL,
  FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE CASCADE,
  FOREIGN KEY (requester_user_id) REFERENCES users(id) ON DELETE CASCADE,
  FOREIGN KEY (target_user_id) REFERENCES users(id) ON DELETE CASCADE,
  KEY idx_event_recognition_event (event_id),
  KEY idx_event_recognition_target (target_user_id),
  KEY idx_event_recognition_requester (requester_user_id)
);

CREATE TABLE source_sync_runs (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  source_key VARCHAR(80) NOT NULL,
  source_url TEXT NOT NULL,
  status ENUM('success','failure') NOT NULL,
  imported_count INT UNSIGNED NOT NULL DEFAULT 0,
  error_code VARCHAR(80) NULL,
  error_message TEXT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  KEY idx_source_sync_runs_source_created (source_key, created_at),
  KEY idx_source_sync_runs_status_created (status, created_at)
);

CREATE TABLE IF NOT EXISTS email_action_tokens (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  identity_id BIGINT UNSIGNED NOT NULL,
  kind VARCHAR(32) NOT NULL,
  token_hash CHAR(64) NOT NULL,
  email_snapshot VARCHAR(191) NOT NULL,
  created_at_ms BIGINT UNSIGNED NOT NULL,
  expires_at_ms BIGINT UNSIGNED NOT NULL,
  consumed_at_ms BIGINT UNSIGNED NULL,
  UNIQUE KEY uniq_email_action_hash (token_hash),
  KEY idx_email_action_identity_time (identity_id, kind, created_at_ms),
  CONSTRAINT fk_email_action_identity FOREIGN KEY (identity_id) REFERENCES user_auth_identities(id) ON DELETE CASCADE
);

CREATE TABLE device_push_tokens (
  session_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL,
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  user_id BIGINT UNSIGNED NOT NULL,
  platform ENUM('android','ios','web') NOT NULL,
  token VARCHAR(512) NOT NULL,
  social_enabled BOOLEAN NOT NULL DEFAULT FALSE,
  event_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uniq_device_push_token (token),
  KEY idx_device_push_tokens_user (user_id),
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE event_submissions (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  submitter_user_id BIGINT UNSIGNED NULL,
  name VARCHAR(255) NOT NULL,
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  venue VARCHAR(255) NOT NULL,
  detailed_address TEXT NULL,
  description TEXT NULL,
  review_status ENUM('pending','approved','rejected') NOT NULL DEFAULT 'pending',
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (submitter_user_id) REFERENCES users(id) ON DELETE SET NULL
);

CREATE TABLE event_sync_jobs (
  id VARCHAR(36) PRIMARY KEY,
  scheduled_date DATE NULL,
  status ENUM('running','success','partial','failure') NOT NULL,
  attempts INT UNSIGNED NOT NULL DEFAULT 1,
  sources_json JSON NULL,
  error_code VARCHAR(80) NULL,
  started_at DATETIME NOT NULL,
  finished_at DATETIME NULL,
  UNIQUE KEY uniq_event_sync_daily (scheduled_date),
  KEY idx_event_sync_status (status, started_at)
);

CREATE TABLE event_source_snapshots (
  source_key VARCHAR(80) PRIMARY KEY,
  events_json JSON NOT NULL,
  fetched_at DATETIME NOT NULL
);

CREATE TABLE IF NOT EXISTS account_uploads (
  file_name VARCHAR(64) PRIMARY KEY,
  user_id BIGINT UNSIGNED NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  KEY idx_account_uploads_user (user_id),
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE SET NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS account_upload_cleanup (
  file_name VARCHAR(64) PRIMARY KEY,
  attempts INT UNSIGNED NOT NULL DEFAULT 0,
  last_attempt_at_ms BIGINT UNSIGNED NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS account_legacy_upload_review (
  file_name VARCHAR(64) PRIMARY KEY,
  reason VARCHAR(32) NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS user_legal_consents (
  user_id BIGINT UNSIGNED NOT NULL,
  version VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  accepted_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (user_id, version),
  CONSTRAINT fk_legal_consent_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

-- Personal evidence expires after 90 days and is erased immediately on account deletion.
CREATE TABLE IF NOT EXISTS content_reports (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  reporter_user_id BIGINT UNSIGNED NULL,
  target_type ENUM('user','booking','circle') NOT NULL,
  target_user_id BIGINT UNSIGNED NULL,
  event_id BIGINT UNSIGNED NULL,
  day_index INT UNSIGNED NULL,
  circle_id BIGINT UNSIGNED NULL,
  target_booking_id BIGINT UNSIGNED NULL,
  reason ENUM('spam','harassment','sexual_content','hate','impersonation','privacy','other') NOT NULL,
  details VARCHAR(1000) NULL,
  target_snapshot JSON NULL,
  target_fingerprint CHAR(64) NULL,
  status ENUM('pending','reviewing','resolved','dismissed') NOT NULL DEFAULT 'pending',
  version INT UNSIGNED NOT NULL DEFAULT 1,
  evidence_expires_at DATETIME NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  KEY idx_content_reports_queue (status, id),
  KEY idx_content_reports_reporter (reporter_user_id, created_at),
  KEY idx_content_reports_target (target_user_id),
  KEY idx_content_reports_expiry (evidence_expires_at),
  CONSTRAINT fk_content_reports_reporter FOREIGN KEY (reporter_user_id) REFERENCES users(id) ON DELETE SET NULL,
  CONSTRAINT fk_content_reports_target FOREIGN KEY (target_user_id) REFERENCES users(id) ON DELETE SET NULL,
  CONSTRAINT fk_content_reports_event FOREIGN KEY (event_id) REFERENCES events(id) ON DELETE SET NULL,
  CONSTRAINT fk_content_reports_circle FOREIGN KEY (circle_id) REFERENCES circles(id) ON DELETE SET NULL,
  CONSTRAINT fk_content_reports_booking FOREIGN KEY (target_booking_id) REFERENCES event_bookings(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS content_report_reviews (
  id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
  report_id BIGINT UNSIGNED NOT NULL,
  admin_user_id BIGINT UNSIGNED NULL,
  from_status ENUM('pending','reviewing','resolved','dismissed') NOT NULL,
  to_status ENUM('pending','reviewing','resolved','dismissed') NOT NULL,
  action ENUM('none','suspend_user','remove_booking','remove_circle') NOT NULL,
  note VARCHAR(1000) NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  KEY idx_content_report_reviews_report (report_id, id),
  CONSTRAINT fk_content_report_reviews_report FOREIGN KEY (report_id) REFERENCES content_reports(id) ON DELETE CASCADE,
  CONSTRAINT fk_content_report_reviews_admin FOREIGN KEY (admin_user_id) REFERENCES users(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS line_web_logins (
  id CHAR(64) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
  state_hash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  browser_hash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  verifier VARCHAR(128) CHARACTER SET ascii NULL,
  nonce VARCHAR(128) CHARACTER SET ascii NULL,
  return_path VARCHAR(1024) NOT NULL DEFAULT '/',
  purpose ENUM('login','link') NOT NULL DEFAULT 'login',
  link_user_id BIGINT UNSIGNED NULL,
  link_session_hash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL,
  phase ENUM('pending','exchanging','complete','failed') NOT NULL DEFAULT 'pending',
  profile_json JSON NULL,
  expires_at DATETIME NOT NULL,
  KEY idx_line_web_expiry (expires_at)
) ENGINE=InnoDB;

-- Native iOS Sign in with Apple; encrypted refresh tokens, never raw credentials.
CREATE TABLE IF NOT EXISTS apple_auth_challenges (
    id CHAR(64) PRIMARY KEY, nonce CHAR(64) NOT NULL, purpose VARCHAR(16) NOT NULL,
    user_id BIGINT UNSIGNED NULL, session_hash CHAR(64) NULL, expires_at DATETIME NOT NULL,
    KEY idx_apple_challenge_expiry (expires_at),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
  ) ENGINE=InnoDB;
CREATE TABLE IF NOT EXISTS apple_auth_tokens (
    user_id BIGINT UNSIGNED PRIMARY KEY, refresh_token TEXT NOT NULL,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
  ) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS social_posts (
 id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
 author_id BIGINT UNSIGNED NOT NULL,
 kind ENUM('booking','general') NOT NULL,
 body TEXT NOT NULL,
 visibility ENUM('public','friends','circle') NOT NULL DEFAULT 'public',
 circle_id BIGINT UNSIGNED NULL,
 event_id BIGINT UNSIGNED NULL,
 day_index INT UNSIGNED NULL,
 work_id BIGINT UNSIGNED NULL,
 comments_enabled BOOLEAN NOT NULL DEFAULT TRUE,
 deleted_at DATETIME NULL,
 created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
 updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 UNIQUE KEY uq_social_booking(author_id,event_id,day_index),
 KEY idx_social_feed(deleted_at,id),
 FOREIGN KEY(author_id) REFERENCES users(id) ON DELETE CASCADE,
 FOREIGN KEY(circle_id) REFERENCES circles(id) ON DELETE CASCADE,
 FOREIGN KEY(event_id) REFERENCES events(id) ON DELETE CASCADE,
 FOREIGN KEY(work_id) REFERENCES works(id) ON DELETE SET NULL
);
CREATE TABLE IF NOT EXISTS social_post_media (
 post_id BIGINT UNSIGNED NOT NULL,
 url VARCHAR(255) NOT NULL,
 ordinal INT UNSIGNED NOT NULL,
 PRIMARY KEY(post_id,ordinal),
 KEY idx_social_media_url(url),
 FOREIGN KEY(post_id) REFERENCES social_posts(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS social_comments (
 id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
 post_id BIGINT UNSIGNED NOT NULL,
 author_id BIGINT UNSIGNED NOT NULL,
 parent_id BIGINT UNSIGNED NULL,
 body TEXT NOT NULL,
 deleted_at DATETIME NULL,
 created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
 KEY idx_social_comments(post_id,id),
 FOREIGN KEY(post_id) REFERENCES social_posts(id) ON DELETE CASCADE,
 FOREIGN KEY(author_id) REFERENCES users(id) ON DELETE CASCADE,
 FOREIGN KEY(parent_id) REFERENCES social_comments(id) ON DELETE SET NULL
);
CREATE TABLE IF NOT EXISTS social_likes (
 post_id BIGINT UNSIGNED NOT NULL,
 user_id BIGINT UNSIGNED NOT NULL,
 created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
 PRIMARY KEY(post_id,user_id),
 FOREIGN KEY(post_id) REFERENCES social_posts(id) ON DELETE CASCADE,
 FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS social_notifications (
 id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
 recipient_id BIGINT UNSIGNED NOT NULL,
 post_id BIGINT UNSIGNED NOT NULL,
 kind ENUM('like','comment','reply') NOT NULL,
 is_read BOOLEAN NOT NULL DEFAULT FALSE,
 updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
 UNIQUE KEY uq_social_notification(recipient_id,post_id,kind),
 FOREIGN KEY(recipient_id) REFERENCES users(id) ON DELETE CASCADE,
 FOREIGN KEY(post_id) REFERENCES social_posts(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS social_reports (
 id BIGINT UNSIGNED PRIMARY KEY AUTO_INCREMENT,
 reporter_id BIGINT UNSIGNED NULL,
 post_id BIGINT UNSIGNED NOT NULL,
 comment_id BIGINT UNSIGNED NULL,
 target_author_id BIGINT UNSIGNED NULL,
 reason VARCHAR(40) NOT NULL,
 details VARCHAR(1000) NOT NULL DEFAULT '',
 evidence_json JSON NULL,
 evidence_expires_at DATETIME NOT NULL,
 status ENUM('pending','resolved','dismissed') NOT NULL DEFAULT 'pending',
 reviewed_by BIGINT UNSIGNED NULL,
 reviewed_at DATETIME NULL,
 created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
 KEY idx_social_reports(status,id),
 FOREIGN KEY(reporter_id) REFERENCES users(id) ON DELETE SET NULL,
 FOREIGN KEY(post_id) REFERENCES social_posts(id) ON DELETE CASCADE,
 FOREIGN KEY(comment_id) REFERENCES social_comments(id) ON DELETE SET NULL,
 FOREIGN KEY(target_author_id) REFERENCES users(id) ON DELETE SET NULL,
 FOREIGN KEY(reviewed_by) REFERENCES users(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS work_aliases (
 normalized_alias VARCHAR(191) CHARACTER SET utf8mb4 COLLATE utf8mb4_bin PRIMARY KEY,
 alias_name VARCHAR(191) NOT NULL,
 work_id BIGINT UNSIGNED NOT NULL,
 KEY idx_work_alias_owner(work_id),
 FOREIGN KEY(work_id) REFERENCES works(id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS venue_geocodes (
  address_hash CHAR(64) PRIMARY KEY,
  query_text VARCHAR(1024) NOT NULL,
  latitude DOUBLE NULL,
  longitude DOUBLE NULL,
  status VARCHAR(32) NOT NULL,
  fetched_at DATETIME NULL,
  expires_at DATETIME NULL,
  retry_after DATETIME NULL,
  failure_reason VARCHAR(64) NULL,
  resolution_version INT NOT NULL DEFAULT 1
);
CREATE TABLE IF NOT EXISTS venue_geocode_usage (
  usage_day DATE PRIMARY KEY,
  attempts INT UNSIGNED NOT NULL DEFAULT 0
);
