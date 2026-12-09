import crypto from 'node:crypto';
// Adapt older focused fixtures to the new session model without changing their domain data.
export function seedLegacySessions(db) {
  db.exec('CREATE UNIQUE INDEX IF NOT EXISTS test_user_session_user_id ON users(id)');
  db.function('UNIX_TIMESTAMP', {varargs:true}, (...args)=>Math.floor(args.length ? Date.parse(String(args[0]).replace(' ','T').replace(/Z?$/,'Z'))/1000 : Date.now()/1000));
  if (!db.prepare("SELECT name FROM pragma_function_list WHERE name='utc_timestamp'").get()) db.function('UTC_TIMESTAMP',()=>new Date().toISOString());
  db.exec(`CREATE TABLE IF NOT EXISTS user_sessions(token_digest TEXT,id TEXT UNIQUE,user_id INTEGER REFERENCES users(id) ON DELETE CASCADE,
    account_key TEXT,created_at_ms INTEGER,last_seen_at_ms INTEGER,expires_at_ms INTEGER,revoked_at_ms INTEGER,
    PRIMARY KEY(token_digest,user_id));`);
  for (const user of db.prepare('SELECT * FROM users').all()) {
    if (!user.session_token) continue;
    const id=crypto.createHash('sha256').update(`${user.id}:${user.session_token}`).digest('hex');
    db.prepare('INSERT OR IGNORE INTO user_sessions(token_digest,id,user_id,account_key,created_at_ms,last_seen_at_ms,expires_at_ms) VALUES(?,?,?,?,?,?,?)')
      .run(user.session_token,id,user.id,user.session_token,Date.now(),Date.now(),Date.parse('2099-01-01'));
  }
  if (db.prepare("SELECT name FROM sqlite_master WHERE name='device_push_tokens'").get()) {
    if (!db.prepare('PRAGMA table_info(device_push_tokens)').all().some(r=>r.name==='session_id')) db.exec('ALTER TABLE device_push_tokens ADD COLUMN session_id TEXT');
    db.exec('UPDATE device_push_tokens SET session_id=(SELECT id FROM user_sessions WHERE user_id=device_push_tokens.user_id LIMIT 1)');
  }
}
