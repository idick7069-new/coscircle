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

-- Apply on the existing DB before switching the API. Runtime ensures the nullable push-session column
-- and imports valid legacy digests without overwriting revocation tombstones.
