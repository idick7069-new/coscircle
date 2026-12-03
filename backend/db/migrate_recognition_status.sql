-- Reapply only the previously missed recognition status migration.
-- Back up event_recognition_requests before running on an existing database.
ALTER TABLE event_recognition_requests MODIFY COLUMN status
  ENUM('pending','come','busy','accepted','declined','expired','cancelled') NOT NULL DEFAULT 'pending';
UPDATE event_recognition_requests SET status='accepted' WHERE status='come';
UPDATE event_recognition_requests SET status='declined' WHERE status='busy';
ALTER TABLE event_recognition_requests MODIFY COLUMN status
  ENUM('pending','accepted','declined','expired','cancelled') NOT NULL DEFAULT 'pending';
