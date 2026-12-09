import crypto from 'node:crypto';
import {inTransaction} from './db-transaction.js';

export const sessionLifetimeMs = 30 * 86400000;
const renewalIntervalMs = 3600000;
export const userSessionTableSql = `CREATE TABLE IF NOT EXISTS user_sessions (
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
)`;
const validAlias = alias => { if (!/^[a-z_][a-z0-9_]*$/i.test(alias)) throw Error('invalid_sql_alias'); return alias; };
export function sessionPredicate(alias, token = '?') {
  validAlias(alias);
  if (token !== '?' && !/^[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*$/i.test(token)) throw Error('invalid_session_reference');
  return `EXISTS (SELECT 1 FROM user_sessions auth_session WHERE auth_session.user_id=${alias}.id
    AND auth_session.account_key=${alias}.session_token AND auth_session.token_digest=${token}
    AND auth_session.revoked_at_ms IS NULL AND auth_session.expires_at_ms>UNIX_TIMESTAMP(UTC_TIMESTAMP())*1000)`;
}
export function pushSessionPredicate(userAlias, tokenAlias = 't') {
  validAlias(userAlias); validAlias(tokenAlias);
  return `EXISTS (SELECT 1 FROM user_sessions push_session WHERE push_session.id=${tokenAlias}.session_id
    AND push_session.user_id=${userAlias}.id AND push_session.account_key=${userAlias}.session_token
    AND push_session.revoked_at_ms IS NULL AND push_session.expires_at_ms>UNIX_TIMESTAMP(UTC_TIMESTAMP())*1000)`;
}

export async function migrateLegacySessions(db) {
  // Revoked legacy rows are tombstones until expiry. Re-running cannot resurrect them.
  await db.execute(`INSERT IGNORE INTO user_sessions
    (token_digest,id,user_id,account_key,created_at_ms,last_seen_at_ms,expires_at_ms)
    SELECT session_token,SHA2(CONCAT('coscircle-session:',session_token),256),id,session_token,
      UNIX_TIMESTAMP(UTC_TIMESTAMP())*1000,UNIX_TIMESTAMP(UTC_TIMESTAMP())*1000,UNIX_TIMESTAMP(session_expires_at)*1000
    FROM users WHERE session_token IS NOT NULL AND session_expires_at>UTC_TIMESTAMP()`);
  await db.execute(`UPDATE device_push_tokens t JOIN users u ON u.id=t.user_id
    JOIN user_sessions s ON s.user_id=u.id AND s.token_digest=u.session_token
    LEFT JOIN user_sessions bound ON bound.id=t.session_id
    SET t.session_id=s.id WHERE s.revoked_at_ms IS NULL
      AND (t.session_id IS NULL OR bound.account_key<>u.session_token)`);
}

export async function issueUserSession(db, userId, digest, {now = Date.now(), expectedPasswordHash} = {}) {
  const [[user]] = await db.execute('SELECT * FROM users WHERE id=? FOR UPDATE', [userId]);
  if (!user || user.account_status !== 'active' || (user.is_test_account && !user.can_view_test_data && !user.is_admin)) {
    throw Object.assign(Error('authentication_required'), {code:'authentication_required', status:401});
  }
  if (expectedPasswordHash !== undefined) {
    const [[identity]] = await db.execute("SELECT password_hash FROM user_auth_identities WHERE user_id=? AND provider='email' FOR UPDATE", [userId]);
    if (identity?.password_hash !== expectedPasswordHash) throw Object.assign(Error('invalid_credentials'), {code:'invalid_credentials',status:401});
  }
  let key = user.session_token;
  if (!key) {
    key = 'sha256:' + crypto.randomBytes(32).toString('hex');
    await db.execute('UPDATE users SET session_token=?,session_expires_at=NULL WHERE id=?', [key,userId]);
  }
  const id = crypto.randomBytes(32).toString('hex');
  await db.execute(`INSERT INTO user_sessions (token_digest,id,user_id,account_key,created_at_ms,last_seen_at_ms,expires_at_ms)
    VALUES (?,?,?,?,?,?,?)`, [digest,id,userId,key,now,now,now+sessionLifetimeMs]);
  return {id, expiresAt:now+sessionLifetimeMs};
}

export async function findSessionUser(db, digest, {now = Date.now(), renew = false} = {}) {
  if (typeof digest !== 'string' || !digest || digest.length > 191) return null;
  const [[row]] = await db.execute(`SELECT u.id,u.session_token,u.account_status,u.is_admin,u.is_test_account,u.can_view_test_data,s.id AS auth_session_id,s.token_digest AS auth_session_digest,
    s.last_seen_at_ms AS auth_last_seen_at_ms,s.expires_at_ms AS auth_expires_at_ms FROM users u
    JOIN user_sessions s ON s.user_id=u.id AND s.account_key=u.session_token
    WHERE s.token_digest=? AND s.revoked_at_ms IS NULL AND s.expires_at_ms>?
      AND u.account_status='active' AND (u.is_test_account=FALSE OR u.can_view_test_data=TRUE OR u.is_admin=TRUE)`, [digest,now]);
  if (!row) return null;
  if (renew && (Number(row.auth_last_seen_at_ms) <= now-renewalIntervalMs || Number(row.auth_expires_at_ms) <= now+renewalIntervalMs)) {
    // Match sensitive-operation/logout lock ordering: account row, then device session.
    await inTransaction(db, async connection => {
      const [[user]] = await connection.execute('SELECT * FROM users WHERE id=? FOR UPDATE',[row.id]);
      if (!await validUserSession(connection,user,digest)) return;
      await connection.execute(`UPDATE user_sessions SET last_seen_at_ms=?,expires_at_ms=?
        WHERE token_digest=? AND account_key=? AND revoked_at_ms IS NULL
        AND expires_at_ms>? AND (last_seen_at_ms<=? OR expires_at_ms<=?)`,
        [now,now+sessionLifetimeMs,digest,user.session_token,now,now-renewalIntervalMs,now+renewalIntervalMs]);
    });
    // Return only the state that is still valid after the write, including concurrent revocation.
    return findSessionUser(db,digest,{now});
  }
  return row;
}
export async function validUserSession(db, user, digest) {
  if (!user || !digest || user.account_status !== 'active') return false;
  const [[row]] = await db.execute(`SELECT token_digest FROM user_sessions WHERE user_id=? AND account_key=?
    AND token_digest=? AND revoked_at_ms IS NULL AND expires_at_ms>UNIX_TIMESTAMP(UTC_TIMESTAMP())*1000 FOR UPDATE`, [user.id,user.session_token,digest]);
  return row?.token_digest === digest;
}
export async function lockSessionUser(db, digest) {
  const reference = await findSessionUser(db,digest);
  if (!reference) return null;
  const [[user]] = await db.execute('SELECT * FROM users WHERE id=? FOR UPDATE',[reference.id]);
  return await validUserSession(db,user,digest) ? user : null;
}
export async function revokeUserSession(db, digest, now = Date.now()) {
  const reference = await findSessionUser(db,digest,{now});
  if (!reference) return;
  const [[user]] = await db.execute('SELECT * FROM users WHERE id=? FOR UPDATE',[reference.id]);
  if (!await validUserSession(db,user,digest)) return;
  await db.execute('UPDATE user_sessions SET revoked_at_ms=? WHERE token_digest=? AND revoked_at_ms IS NULL',[now,digest]);
  await db.execute('DELETE FROM device_push_tokens WHERE user_id=? AND session_id=?',[user.id,reference.auth_session_id]);
}
export async function sessionMediaViewer(db, userId, {sessionId, digest} = {}) {
  if (!userId) return null;
  const params = [userId];
  const predicate = sessionId ? 's.id=?' : digest ? 's.token_digest=?' : 's.token_digest=u.session_token';
  if (sessionId || digest) params.push(sessionId || digest);
  const [[row]] = await db.execute(`SELECT u.id,u.is_admin,u.is_test_account,u.can_view_test_data,s.id AS media_session_id,s.token_digest AS media_session_digest FROM users u
    JOIN user_sessions s ON s.user_id=u.id AND s.account_key=u.session_token
    WHERE u.id=? AND ${predicate} AND s.revoked_at_ms IS NULL AND s.expires_at_ms>UNIX_TIMESTAMP(UTC_TIMESTAMP())*1000
      AND u.account_status='active' AND (u.is_test_account=FALSE OR u.can_view_test_data=TRUE OR u.is_admin=TRUE)`,params);
  return row ? {...row,session_token:row.media_session_digest} : null;
}
