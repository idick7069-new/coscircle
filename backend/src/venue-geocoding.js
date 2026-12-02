import crypto from 'node:crypto';
import fs from 'node:fs';
import {knownVenue, normalizeVenueText} from './venue-catalog.js';

export const geocodingResolutionVersion = 3;

export const venueGeocodingSchema = `CREATE TABLE IF NOT EXISTS venue_geocodes (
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
)`;
export const venueGeocodingUsageSchema = `CREATE TABLE IF NOT EXISTS venue_geocode_usage (
  usage_day DATE PRIMARY KEY, attempts INT UNSIGNED NOT NULL DEFAULT 0
)`;

export async function ensureVenueGeocodingSchema(db) {
  await db.execute(venueGeocodingSchema);
  await db.execute(venueGeocodingUsageSchema);
  const [columns] = await db.query('SHOW COLUMNS FROM venue_geocodes');
  const names = new Set(columns.map(column => column.Field));
  if (!names.has('failure_reason')) await db.execute('ALTER TABLE venue_geocodes ADD COLUMN failure_reason VARCHAR(64) NULL');
  if (!names.has('resolution_version')) await db.execute('ALTER TABLE venue_geocodes ADD COLUMN resolution_version INT NOT NULL DEFAULT 1');
}

export function venueQuery(event) {
  const normalize = value => String(value ?? '').normalize('NFKC').replace(/[区园号]/g, c => ({区:'區',园:'園',号:'號'})[c]).replace(/\s+/g, ' ').trim();
  const address = normalize(event.detailedAddress ?? event.detailed_address);
  // A street address identifies the building; floors and booth notes are not geocodable.
  const street = address.match(/^.*?(?:市|縣).*?(?:路|街|道|巷|弄).*?[0-9一二三四五六七八九十]+(?:之[0-9]+)?號/);
  const known = knownVenue(event.venue);
  // An explicit conflicting street address always wins over the venue catalog.
  if (known && (!address || address === normalize(event.venue) ||
      (street && normalizeVenueText(street[0]) === normalizeVenueText(known.address)))) {
    return known.query ?? known.address;
  }
  if (street) return street[0].replace(/\s+/g, '').slice(0, 1024);
  const venue = normalize(event.venue)
    .replace(/^\[(?:北|中|南|東)部\]\s*/, '')
    .replace(/\s*[Bb]?\d+\s*[Ff](?:\s|$|[&(（]).*$/, '')
    .replace(/[（(](?:靠近|入口|出口|活動會館).*?[）)]/g, '')
    .trim();
  return [...new Set([address, venue].filter(Boolean))].join(' ')
    .replace(/(?<=[\u3400-\u9fff])\s+(?=[\u3400-\u9fff])/g, '')
    .replace(/(?<=\d)\s+(?=號|樓)/g, '').trim().slice(0, 1024);
}
export function venueHash(query) {
  return crypto.createHash('sha256').update(query.toLowerCase()).digest('hex');
}
export function geocodingConfig() {
  try {
    const config = JSON.parse(fs.readFileSync(process.env.GEOCODING_CONFIG_FILE ?? '/etc/coscircle/geocoding.json', 'utf8'));
    const dailyLimit = Math.min(500, Math.max(1, Number(config.dailyLimit) || 100));
    return config.apiKey ? {apiKey: String(config.apiKey), dailyLimit} : null;
  } catch { return null; }
}

function addressPart(value) {
  return normalizeVenueText(value).replace(/([一二三四五六七八九十])段/g, (_, n) => `${'一二三四五六七八九十'.indexOf(n) + 1}段`);
}

export function matchesStreetAddress(result, query) {
  const component = type => result.address_components?.find(part => part.types?.includes(type))?.long_name;
  if (component('country') !== '台灣' && component('country') !== '臺灣' &&
      !result.address_components?.some(part => part.types?.includes('country') && part.short_name === 'TW')) return false;
  const route = component('route'), number = component('street_number');
  const city = component('administrative_area_level_1') ?? component('locality');
  if (!route || !number || !city) return false;
  const input = addressPart(query);
  const district = input.match(/(?:市|縣)([^市縣]{1,6}?(?:區|鄉|鎮|市))/)?.[1];
  if (district && !result.address_components?.some(part =>
    part.types?.some(type => ['administrative_area_level_2', 'administrative_area_level_3', 'locality', 'sublocality', 'sublocality_level_1'].includes(type)) &&
    addressPart(part.long_name) === district)) return false;
  return input.includes(addressPart(city)) && input.endsWith(addressPart(route) + addressPart(number).replace(/號$/, '') + '號');
}

// Partial matches are accepted only when country, city, route and house number all agree.
export function parseGeocode(body, query = '') {
  if (body?.status === 'ZERO_RESULTS') return {status: 'not_found', reason: 'zero_results'};
  if (body?.status !== 'OK') return {status: 'error', reason: 'provider_error', stop: ['OVER_QUERY_LIMIT', 'OVER_DAILY_LIMIT', 'REQUEST_DENIED'].includes(body?.status)};
  const results = body.results;
  if (!Array.isArray(results) || results.length === 0) return {status: 'needs_review', reason: 'multiple_matches'};
  const matches = results.filter(result => matchesStreetAddress(result, query));
  const result = results.length === 1 ? results[0] : matches.length === 1 ? matches[0] : null;
  if (!result) return {status: 'needs_review', reason: 'multiple_matches'};
  const {lat, lng} = result.geometry?.location ?? {};
  if (typeof lat !== 'number' || typeof lng !== 'number' || !Number.isFinite(lat) || !Number.isFinite(lng) ||
      Math.abs(lat) > 90 || Math.abs(lng) > 180) return {status: 'needs_review', reason: 'invalid_coordinates'};
  const precise = ['ROOFTOP', 'RANGE_INTERPOLATED'].includes(result.geometry?.location_type) ||
    (result.geometry?.location_type === 'GEOMETRIC_CENTER' && result.types?.some(type => ['establishment', 'premise', 'point_of_interest', 'stadium'].includes(type)));
  if (!precise) return {status: 'needs_review', reason: 'coarse_location'};
  if (result.partial_match && !matchesStreetAddress(result, query)) return {status: 'needs_review', reason: 'partial_match'};
  return {status: 'success', latitude: lat, longitude: lng};
}

export async function requestGeocode(query, config, fetchImpl = fetch) {
  const url = new URL('https://maps.googleapis.com/maps/api/geocode/json');
  url.search = new URLSearchParams({address: query, language: 'zh-TW', region: 'tw', key: config.apiKey}).toString();
  try {
    const response = await fetchImpl(url, {signal: AbortSignal.timeout(10000)});
    if (!response.ok) return {status: 'error', reason: 'http_error', stop: [401, 403, 429].includes(response.status)};
    return parseGeocode(await response.json(), query);
  } catch { return {status: 'error', reason: 'network_error'}; }
}

export async function readVenueLocation(db, event) {
  const query = venueQuery(event);
  if (!query) return {status: 'missing_address'};
  const [rows] = await db.execute(`SELECT latitude, longitude FROM venue_geocodes
    WHERE address_hash = ? AND status = 'success' AND expires_at > UTC_TIMESTAMP()`, [venueHash(query)]);
  return rows[0] ? {status: 'success', latitude: Number(rows[0].latitude), longitude: Number(rows[0].longitude)} : {status: 'unavailable'};
}

// A separate queue: failures must never mark a scraped source as failed or re-fetch it.
export async function backfillVenueLocations(pool, {config = geocodingConfig(), lookup = requestGeocode} = {}) {
  if (!config) return {status: 'disabled', queried: 0};
  const db = await pool.getConnection();
  let locked = false;
  const summary = {status: 'success', queried: 0, success: 0, unresolved: 0, cached: 0};
  try {
    const [[lock]] = await db.query("SELECT GET_LOCK('coscircle_venue_geocoding', 0) AS acquired");
    locked = Number(lock.acquired) === 1;
    if (!locked) return {status: 'busy', queried: 0};
    // Purge expired Google coordinates even if their events are no longer approved.
    await db.execute(`UPDATE venue_geocodes SET latitude = NULL, longitude = NULL, status = 'expired'
      WHERE expires_at <= UTC_TIMESTAMP() AND (latitude IS NOT NULL OR longitude IS NOT NULL)`);
    const [events] = await db.query(`SELECT venue, detailed_address FROM events
      WHERE status = 'approved' AND is_test_event = FALSE ORDER BY start_date DESC`);
    const queries = [...new Set(events.map(venueQuery).filter(Boolean))];
    for (const query of queries) {
      const hash = venueHash(query);
      const [[cached]] = await db.execute(`SELECT 1 AS usable FROM venue_geocodes WHERE address_hash = ?
        AND ((status = 'success' AND expires_at > UTC_TIMESTAMP()) OR (retry_after > UTC_TIMESTAMP() AND resolution_version = ?))`, [hash, geocodingResolutionVersion]);
      if (cached) { summary.cached++; continue; }
      await db.execute(`INSERT IGNORE INTO venue_geocode_usage (usage_day) VALUES (DATE(CONVERT_TZ(UTC_TIMESTAMP(), '+00:00', '+08:00')))`);
      const [reserved] = await db.execute(`UPDATE venue_geocode_usage SET attempts = attempts + 1
        WHERE usage_day = DATE(CONVERT_TZ(UTC_TIMESTAMP(), '+00:00', '+08:00')) AND attempts < ?`, [config.dailyLimit]);
      if (!reserved.affectedRows) { summary.status = 'daily_limit'; break; }
      let result;
      try { result = await lookup(query, config); } catch { result = {status: 'error'}; }
      summary.queried++;
      const ok = result.status === 'success';
      summary[ok ? 'success' : 'unresolved']++;
      const retryHours = ok ? 28 * 24 : result.status === 'error' ? 1 : 7 * 24;
      await db.execute(`INSERT INTO venue_geocodes
        (address_hash, query_text, latitude, longitude, status, fetched_at, expires_at, retry_after, failure_reason, resolution_version)
        VALUES (?, ?, ?, ?, ?, UTC_TIMESTAMP(), DATE_ADD(UTC_TIMESTAMP(), INTERVAL 28 DAY), DATE_ADD(UTC_TIMESTAMP(), INTERVAL ? HOUR), ?, ?)
        ON DUPLICATE KEY UPDATE query_text=VALUES(query_text), latitude=VALUES(latitude), longitude=VALUES(longitude),
          status=VALUES(status), fetched_at=VALUES(fetched_at), expires_at=VALUES(expires_at), retry_after=VALUES(retry_after), failure_reason=VALUES(failure_reason), resolution_version=VALUES(resolution_version)`,
      [hash, query, ok ? result.latitude : null, ok ? result.longitude : null, result.status, retryHours, ok ? null : result.reason ?? 'lookup_error', geocodingResolutionVersion]);
      if (result.stop) { summary.status = 'provider_blocked'; break; }
    }
    return summary;
  } finally {
    try {
      if (locked) await db.query("SELECT RELEASE_LOCK('coscircle_venue_geocoding')");
      db.release();
    } catch { db.destroy(); }
  }
}

export async function tryBackfillVenueLocations(pool) {
  try { return await backfillVenueLocations(pool); }
  catch { console.warn('[venue-geocoding] queue needs retry'); return {status: 'error'}; }
}
