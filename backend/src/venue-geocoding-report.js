import {knownVenue} from './venue-catalog.js';
import {venueQuery, venueHash} from './venue-geocoding.js';

// Reports contain the application's event text and reason codes, never coordinates or credentials.
export async function venueGeocodingReport(db, queryFor = venueQuery) {
  const [events] = await db.query(`SELECT id, name, venue, detailed_address AS detailedAddress FROM events
    WHERE status='approved' AND is_test_event=FALSE ORDER BY id`);
  const [cache] = await db.query('SELECT address_hash,status,failure_reason,resolution_version,expires_at>UTC_TIMESTAMP() AS usable FROM venue_geocodes');
  const byHash = new Map(cache.map(row => [row.address_hash, row]));
  const records = events.map(event => {
    const query = queryFor(event), cached = byHash.get(venueHash(query));
    const resolved = cached?.status === 'success' && Number(cached.usable) === 1;
    const status = resolved ? 'success' : cached?.status === 'success' ? 'expired' : cached?.status ?? 'pending';
    return {...event, query, status,
      reason: resolved ? null : status === 'expired' ? 'cache_expired' : cached?.failure_reason ?? 'legacy_unclassified', catalogId: knownVenue(event.venue)?.id ?? null};
  });
  const reasons = {};
  for (const record of records.filter(record => record.status !== 'success')) reasons[record.reason] = (reasons[record.reason] ?? 0) + 1;
  return {checkedAt: new Date().toISOString(), totalEvents: records.length, resolvedEvents: records.filter(record => record.status === 'success').length,
    unresolvedEvents: records.filter(record => record.status !== 'success').length, reasons, records};
}
