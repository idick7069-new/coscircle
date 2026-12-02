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
