import fs from 'node:fs';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {pathToFileURL} from 'node:url';

// Run inside the staged or active API directory; no credentials are printed.
const root = process.cwd();
const require = createRequire(root + '/package.json');
Object.assign(process.env, require('dotenv').parse(fs.readFileSync('/etc/coscircle/api.env')));
const {createPool} = await import(pathToFileURL(root + '/src/db.js'));
const {readVenueLocation, backfillVenueLocations} = await import(pathToFileURL(root + '/src/venue-geocoding.js'));
const db = createPool();
const base = process.argv[2] ?? 'http://127.0.0.1:8080';
let id;
try {
  const [[before]] = await db.query('SELECT COUNT(*) AS count FROM source_sync_runs');
  const repeat = await backfillVenueLocations(db);
  assert.equal(repeat.queried, 0, 'cached backfill must not query provider again');
  const [[after]] = await db.query('SELECT COUNT(*) AS count FROM source_sync_runs');
  assert.equal(before.count, after.count, 'geocoding must not fetch event sources');
  const token = crypto.randomBytes(32).toString('hex');
  const digest = 'sha256:' + crypto.createHash('sha256').update(token).digest('hex');
  const code = crypto.randomBytes(16).toString('hex');
  const [created] = await db.execute(`INSERT INTO users
    (provider,provider_user_id,public_code,nickname,gender,is_test_account,can_view_test_data,session_token,session_expires_at)
    VALUES ('venue-qa',?,?,'[隔離驗證] 位置功能','private',TRUE,TRUE,?,DATE_ADD(UTC_TIMESTAMP(),INTERVAL 10 MINUTE))`, [code,code,digest]);
  id = created.insertId;
  const [events] = await db.query("SELECT id,venue,detailed_address,is_test_event FROM events WHERE status='approved'");
  let resolved = 0, unavailable = 0;
  // Real HTTP responses must match cache lookup without modifying shared locations.
  for (const event of events) {
    const response = await fetch(`${base}/api/events/${event.id}/venue-location`, {headers: {Authorization: `Bearer ${token}`}});
    assert.equal(response.status, 200);
    const actual = await response.json();
    const expected = await readVenueLocation(db, event);
    assert.deepEqual(actual, expected);
    if (!event.is_test_event) actual.status === 'success' ? resolved++ : unavailable++;
  }
  const unauth = await fetch(`${base}/api/events/${events[0].id}/venue-location`);
  assert.equal(unauth.status, 401);
  const missing = await fetch(`${base}/api/events/999999999/venue-location`, {headers: {Authorization: `Bearer ${token}`}});
  assert.equal(missing.status, 404);
  console.log(JSON.stringify({ok:true, resolvedEvents:resolved, unavailableEvents:unavailable, repeatProviderRequests:repeat.queried, eventSourceRunsUnchanged:true, unauthenticatedStatus:unauth.status, missingEventStatus:missing.status}));
} catch {
  console.error('Venue verification failed; credentials and HTTP bodies are suppressed.');
  process.exitCode = 1;
} finally {
  if (id) await db.execute("DELETE FROM users WHERE id=? AND provider='venue-qa'", [id]);
  await db.end();
}
